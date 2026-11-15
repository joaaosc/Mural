import AppKit
import ExtensionFoundation
import Foundation
import MuralExtensions
import Observation
import SwiftUI

/// Comandos das extensões para os menus. Na abertura do app só a extensão do próprio Mural tem o processo aberto; as de outros
/// desenvolvedores mostram os comandos guardados da última vez que a pessoa abriu a janela de Extensões, para que abrir o app
/// não rode código de terceiros.
@MainActor
@Observable
final class MuralExtensionCatalog {
    struct Entry: Identifiable {
        let identity: AppExtensionIdentity
        let command: ExtensionCommand
        var id: String { identity.bundleIdentifier + ":" + command.id }
    }

    typealias Loader = @Sendable (AppExtensionIdentity) async throws -> [ExtensionCommand]

    static let shared = MuralExtensionCatalog()
    static let cacheKey = "extensionCommandCache"
    static let maximumIdentities = 64

    private(set) var identities: [AppExtensionIdentity] = []
    private(set) var unapprovedCount = 0
    private(set) var error: String?
    private var commandsByIdentity: [String: [ExtensionCommand]] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isOwn: (AppExtensionIdentity) -> Bool
    @ObservationIgnored private let load: Loader
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(
        defaults: UserDefaults = .standard,
        isOwn: @escaping (AppExtensionIdentity) -> Bool = MuralExtensionConnection.isOwnWordCloud,
        load: @escaping Loader = MuralExtensionCatalog.queryCommands
    ) {
        self.defaults = defaults
        self.isOwn = isOwn
        self.load = load
    }

    isolated deinit { observation?.cancel() }

    var entries: [Entry] {
        identities.flatMap { identity in
            (commandsByIdentity[identity.id] ?? []).map { Entry(identity: identity, command: $0) }
        }
    }

    func start() {
        guard observation == nil else { return }
        observation = Task { [weak self] in
            do {
                let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .muralCommands)
                for await state in Observations({ monitor.state }) {
                    guard !Task.isCancelled, let self else { return }
                    self.unapprovedCount = state.unapprovedCount
                    await self.update(state.identities)
                }
            } catch {
                self?.error = error.localizedDescription
                self?.observation = nil
            }
        }
    }

    /// Nova lista do monitor: a do Mural é consultada agora; as de terceiros vêm do cache. A lista só troca quando a nova está
    /// pronta (esvaziar antes fazia os menus piscarem), e quem sumiu do monitor sai também do cache.
    func update(_ identities: [AppExtensionIdentity]) async {
        generation += 1
        let current = generation
        let identities = Array(identities.prefix(Self.maximumIdentities))
        let cache = readCache().filter { id, _ in identities.contains { $0.id == id } }
        var commands: [String: [ExtensionCommand]] = [:]
        var failures: [String] = []
        for identity in identities {
            if isOwn(identity) {
                do { commands[identity.id] = try await load(identity) } catch {
                    failures.append("\(identity.localizedName): \(error.localizedDescription)")
                }
            } else if let cached = cache[identity.id] {
                commands[identity.id] = cached
            }
        }
        guard generation == current else { return }
        writeCache(cache)
        self.identities = identities
        commandsByIdentity = commands
        error = failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    /// Pedido explícito da pessoa (janela de Extensões aberta ou extensão escolhida nela): só aqui o processo de uma extensão de
    /// outro desenvolvedor é aberto, e o resultado vai para o cache dos menus.
    @discardableResult
    func refresh(_ identity: AppExtensionIdentity) async throws -> [ExtensionCommand] {
        let commands = try await load(identity)
        guard identities.contains(identity) else { return commands }
        commandsByIdentity[identity.id] = commands
        if !isOwn(identity) {
            var cache = readCache()
            cache[identity.id] = commands
            writeCache(cache)
        }
        return commands
    }

    func refreshAll() async {
        var failures: [String] = []
        for identity in identities {
            do { try await refresh(identity) } catch {
                failures.append("\(identity.localizedName): \(error.localizedDescription)")
            }
        }
        error = failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    nonisolated static func queryCommands(_ identity: AppExtensionIdentity) async throws -> [ExtensionCommand] {
        let connection = try await MuralExtensionConnection(identity: identity)
        do {
            let response = try await connection.send(ExtensionRequest(action: .commands, runID: UUID()))
            await connection.close()
            return response.commands
        } catch {
            await connection.close()
            throw error
        }
    }

    // O cache é arquivo local, mas veio de código de terceiros: só volta o que passa de novo pela validação do contrato.
    private func readCache() -> [String: [ExtensionCommand]] {
        guard let data = defaults.data(forKey: Self.cacheKey),
            let cache = try? JSONDecoder().decode([String: [ExtensionCommand]].self, from: data)
        else { return [:] }
        return cache.filter { ExtensionValidation.commands($0.value) }
    }

    private func writeCache(_ cache: [String: [ExtensionCommand]]) {
        guard let data = try? JSONEncoder().encode(cache) else { return }
        defaults.set(data, forKey: Self.cacheKey)
    }
}

extension ExtensionCommand {
    /// Um nome bem formado (o contrato já recusa os outros) pode não existir neste macOS: sem a troca, o botão ficaria sem ícone.
    var displaySymbol: String {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil) == nil ? "puzzlepiece.extension" : symbol
    }
}

struct MuralExtensionCommands: View {
    let tabs: MuralTabs
    let zone: ExtensionZone
    var catalog = MuralExtensionCatalog.shared

    var body: some View {
        ForEach(catalog.entries.filter { $0.command.zones.contains(zone) }) { entry in
            Button {
                MuralExtensionsWindow.open(tabs: tabs, identity: entry.identity, command: entry.command)
            } label: {
                Label(entry.command.title, systemImage: entry.command.displaySymbol)
            }
            .help("\(entry.identity.localizedName) — requer autorização antes de receber texto")
            .accessibilityIdentifier("extension-command-\(entry.id)")
        }
    }
}
