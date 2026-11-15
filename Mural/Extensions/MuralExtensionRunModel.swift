import ExtensionFoundation
import Foundation
import MuralExtensions
import Observation
import SwiftUI

/// O que a janela usa para conversar com uma extensão. A conexão real é `MuralExtensionConnection`; os testes usam uma falsa.
nonisolated protocol MuralExtensionChannel: Sendable {
    func send(_ request: ExtensionRequest) async throws -> ExtensionResponse
    func close() async
}

extension MuralExtensionConnection: MuralExtensionChannel {}

/// Estado da janela de Extensões: a extensão escolhida, a autorização pendente e a execução. Mora num modelo que a janela possui
/// (não em `@State` da view) para que fechar a janela cancele o envio e reabri-la por um comando não jogue fora um resultado
/// ainda não guardado nem uma execução em curso.
@MainActor
@Observable
final class MuralExtensionRunModel {
    struct Authorization: Identifiable {
        let id = UUID()
        let identity: AppExtensionIdentity
        let command: ExtensionCommand
        let scope: MuralExtensionContext.Scope
        let session: BoardWindowSession?
    }

    struct Progress: Equatable {
        let done: Int
        let total: Int
    }

    typealias Connect = @Sendable (AppExtensionIdentity) async throws -> any MuralExtensionChannel

    let tabs: MuralTabs
    var selected: AppExtensionIdentity?
    var commands: [ExtensionCommand] = []
    var scope: MuralExtensionContext.Scope = .selection
    var authorization: Authorization?
    var error: String?
    private(set) var running = false
    private(set) var progress: Progress?
    private(set) var words: [WeightedWord] = []
    private(set) var note: String?
    private(set) var resultSession: BoardWindowSession?
    private(set) var resultIsPaid = false
    @ObservationIgnored private var runTask: Task<Void, Never>?
    @ObservationIgnored private let connect: Connect
    @ObservationIgnored private let isAvailable: @MainActor @Sendable (AppExtensionIdentity) -> Bool
    @ObservationIgnored private let isPaid: (AppExtensionIdentity) -> Bool
    @ObservationIgnored private var pendingCommand: ExtensionCommand?
    @ObservationIgnored let purchase: WordCloudPurchase

    init(
        tabs: MuralTabs,
        purchase: WordCloudPurchase = .shared,
        isAvailable: @escaping @MainActor @Sendable (AppExtensionIdentity) -> Bool = {
            MuralExtensionCatalog.shared.identities.contains($0)
        },
        isPaid: @escaping (AppExtensionIdentity) -> Bool = MuralExtensionConnection.isOwnWordCloud,
        connect: @escaping Connect = { try await MuralExtensionConnection(identity: $0) }
    ) {
        self.tabs = tabs
        self.isPaid = isPaid
        self.purchase = purchase
        self.isAvailable = isAvailable
        self.connect = connect
    }

    var hasUnsavedResult: Bool { !words.isEmpty || note != nil }

    /// Pedido vindo de um menu: escolhe a extensão e, quando os comandos chegarem, pede a autorização do comando.
    func request(identity: AppExtensionIdentity?, command: ExtensionCommand?) {
        guard let identity else { return }
        selected = identity
        pendingCommand = command
    }

    func discardResult() {
        words = []
        note = nil
        resultSession = nil
    }

    func supports(_ command: ExtensionCommand, scope: MuralExtensionContext.Scope) -> Bool {
        switch scope {
        case .selection: command.capabilities.contains(.selection)
        case .board: command.capabilities.contains(.board)
        case .library: command.capabilities.contains(.library)
        }
    }

    func requestAuthorization(_ command: ExtensionCommand) {
        guard !running, let selected, supports(command, scope: scope) else { return }
        authorization = Authorization(identity: selected, command: command, scope: scope, session: tabs.selected?.session)
    }

    /// Escolher a extensão na janela é pedido explícito: abre o processo dela e atualiza o cache dos menus.
    func loadCommands() async {
        commands = []
        guard let selected else { return }
        do {
            let loaded = try await MuralExtensionCatalog.shared.refresh(selected)
            guard self.selected == selected, !Task.isCancelled else { return }
            commands = loaded
            if let pendingCommand, let current = loaded.first(where: { $0 == pendingCommand }), supports(current, scope: scope),
                !MuralExtensionConnection.isOwnWordCloud(selected) || purchase.unlocked
            {
                self.pendingCommand = nil
                requestAuthorization(current)
            }
        } catch { self.error = error.localizedDescription }
    }

    /// Começa uma execução autorizada. `running` vira verdadeiro antes de qualquer espera: dois cliques seguidos não abrem duas.
    @discardableResult
    func start(_ authorization: Authorization) -> Bool {
        guard !running else { return false }
        running = true
        words = []
        note = nil
        error = nil
        progress = nil
        runTask = Task {
            await run(authorization)
            running = false
            progress = nil
        }
        return true
    }

    func cancel() { runTask?.cancel() }

    private func run(_ authorization: Authorization) async {
        if authorization.scope != .library, tabs.selected?.session !== authorization.session {
            error = "O mural mudou. Confirme novamente o conteúdo a compartilhar."
            return
        }
        let identity = authorization.identity
        guard isAvailable(identity) else {
            error = "A extensão não está mais disponível."
            return
        }
        let paid = isPaid(identity)
        if paid {
            await purchase.refresh()
            // A compra pode ter sido revogada entre a autorização e a execução: sem aviso, o botão pareceria não fazer nada.
            guard purchase.unlocked else {
                error = "A Nuvem de Palavras precisa ser comprada antes de executar."
                return
            }
        }
        let runID = UUID()
        let channel: any MuralExtensionChannel
        do { channel = try await connect(identity) } catch {
            self.error = error.localizedDescription
            return
        }
        do {
            _ = try await channel.send(ExtensionRequest(action: .begin, runID: runID, commandID: authorization.command.id))
            if authorization.scope != .library, tabs.selected?.session !== authorization.session {
                throw MuralExtensionContext.Failure.changed
            }
            let isAvailable = isAvailable
            let report = try await MuralExtensionContext(tabs: tabs).collect(scope: authorization.scope) { texts in
                guard await isAvailable(identity) else { throw MuralExtensionConnection.Failure.invalidResponse }
                _ = try await channel.send(ExtensionRequest(action: .append, runID: runID, texts: texts))
            } progress: { done, total in
                self.progress = Progress(done: done, total: total)
            }
            let result = try await channel.send(ExtensionRequest(action: .finish, runID: runID))
            await channel.close()
            words = WordCloudLayout.ordered(result.words)
            note = result.note
            resultSession = authorization.session
            resultIsPaid = paid
            if !report.exclusions.isEmpty { error = report.exclusions.joined(separator: "\n") }
        } catch {
            if Task.isCancelled {
                // A tarefa desta execução já está cancelada: o aviso à extensão vai numa tarefa nova, que não herda isso.
                Task {
                    _ = try? await channel.send(ExtensionRequest(action: .cancel, runID: runID))
                    await channel.close()
                }
            } else {
                await channel.close()
            }
            self.error = error.localizedDescription
        }
    }
}
