import AppKit
import ExtensionFoundation
import Foundation
import MuralExtensions
import Observation
import SwiftUI

@MainActor
@Observable
final class MuralExtensionCatalog {
    struct Entry: Identifiable {
        let identity: AppExtensionIdentity
        let command: ExtensionCommand
        var id: String { identity.bundleIdentifier + ":" + command.id }
    }

    static let shared = MuralExtensionCatalog()
    private(set) var entries: [Entry] = []
    private(set) var error: String?
    private var observation: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?

    func start() {
        guard observation == nil else { return }
        observation = Task { [weak self] in
            do {
                let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .muralCommands)
                for await identities in Observations({ monitor.identities }) {
                    guard !Task.isCancelled, let self else { return }
                    self.refreshTask?.cancel()
                    self.entries = []
                    self.refreshTask = Task { await self.refresh(identities) }
                }
            } catch {
                self?.error = error.localizedDescription
                self?.observation = nil
            }
        }
    }

    private func refresh(_ identities: [AppExtensionIdentity]) async {
        var available: [Entry] = []
        var failures: [String] = []
        for identity in identities.prefix(64) {
            guard !Task.isCancelled else { return }
            do {
                let connection = try await MuralExtensionConnection(identity: identity)
                do {
                    let response = try await connection.send(ExtensionRequest(action: .commands, runID: UUID()))
                    await connection.close()
                    try Task.checkCancellation()
                    available.append(contentsOf: response.commands.map { Entry(identity: identity, command: $0) })
                    entries = available
                } catch {
                    await connection.close()
                    throw error
                }
            } catch {
                guard !Task.isCancelled else { return }
                failures.append("\(identity.localizedName): \(error.localizedDescription)")
            }
        }
        if identities.count > 64 { failures.append("O limite de 64 extensões disponíveis foi atingido.") }
        entries = available
        error = failures.isEmpty ? nil : failures.joined(separator: "\n")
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
