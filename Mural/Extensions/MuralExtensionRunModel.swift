import AppKit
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
        var selectedIDs: Set<UUID>? = nil
        var message = ""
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
    /// Aviso que não impede o resultado (murais ilegíveis que ficaram de fora de "Todos os murais").
    private(set) var notice: String?
    /// Guardar no mural: trava contra clique duplo e diz onde o resultado foi guardado.
    var saving = false
    var savedMessage: String?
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

    var hasResult: Bool { !words.isEmpty || note != nil }
    var hasUnsavedResult: Bool { hasResult && savedMessage == nil }

    /// A Nuvem de Palavras escolhida, ainda sem compra: os comandos aparecem, mas não executam.
    var isLocked: Bool { selected.map(isPaid) == true && !purchase.unlocked }

    var isAskingConsent: Bool {
        get { authorization != nil }
        set { if !newValue { authorization = nil } }
    }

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
        savedMessage = nil
    }

    func supports(_ command: ExtensionCommand, scope: MuralExtensionContext.Scope) -> Bool {
        switch scope {
        case .selection: command.capabilities.contains(.selection)
        case .board: command.capabilities.contains(.board)
        case .library: command.capabilities.contains(.library)
        }
    }

    /// Monta o pedido de consentimento com o que vai sair, congelando a seleção do momento do clique.
    func requestAuthorization(_ command: ExtensionCommand) async {
        guard !running, let selected, supports(command, scope: scope) else { return }
        let scope = scope
        let session = tabs.selected?.session
        let selectedIDs = scope == .selection ? session?.selectedItemIDs : nil
        if let selectedIDs, selectedIDs.isEmpty {
            error = MuralExtensionContext.Failure.emptySelection.localizedDescription
            return
        }
        var libraryCount = 0
        if scope == .library {
            do { libraryCount = try await MuralExtensionContext(tabs: tabs).libraryBoardCount() } catch {
                self.error = error.localizedDescription
                return
            }
        }
        guard !running, self.selected == selected else { return }
        let message = Self.consentMessage(
            extensionName: selected.localizedName, bundleIdentifier: selected.bundleIdentifier,
            isOwn: MuralExtensionConnection.isOwnWordCloud(selected), scope: scope,
            selectionCount: selectedIDs?.count ?? 0, boardTitle: session?.title, libraryCount: libraryCount)
        authorization = Authorization(
            identity: selected, command: command, scope: scope, session: session, selectedIDs: selectedIDs, message: message)
    }

    /// Texto do consentimento (diretrizes 4.7.3 e 5.1.1): quem recebe, que tipo de texto sai e de onde.
    static func consentMessage(
        extensionName: String, bundleIdentifier: String, isOwn: Bool, scope: MuralExtensionContext.Scope,
        selectionCount: Int, boardTitle: String?, libraryCount: Int
    ) -> String {
        let source: String
        let kinds: String
        switch scope {
        case .selection:
            source = selectionCount == 1 ? "a seleção de 1 cartão" : "a seleção de \(selectionCount) cartões"
            kinds = "títulos e textos dos cartões, legendas e listas"
        case .board:
            source = "o mural “\(boardTitle ?? "sem título")”"
            kinds = "título do mural, títulos e textos dos cartões, legendas, listas e textos livres"
        case .library:
            source = libraryCount == 1 ? "o único mural da biblioteca" : "todos os \(libraryCount) murais"
            kinds = "títulos dos murais, títulos e textos dos cartões, legendas, listas e textos livres"
        }
        let origin =
            isOwn
            ? "É a extensão do próprio Mural."
            : "Esta extensão não foi feita pelo Mural, e o Mural não controla o que ela faz com o texto."
        return """
            \(extensionName) (\(bundleIdentifier)) vai receber, só nesta execução, o texto de \(source): \(kinds). \
            O conteúdo de arquivos e fotos não é enviado. \(origin)
            """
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
                await requestAuthorization(current)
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
        notice = nil
        savedMessage = nil
        progress = nil
        runTask = Task {
            await run(authorization)
            running = false
            progress = nil
        }
        return true
    }

    func cancel() { runTask?.cancel() }

    /// Guarda o resultado no mural de onde o texto saiu. A trava liga antes de qualquer espera: dois cliques não guardam duas vezes.
    func save() async {
        guard !saving, savedMessage == nil else { return }
        guard let session = resultSession else {
            error = "Abra um mural antes de executar."
            return
        }
        saving = true
        defer { saving = false }
        if resultIsPaid {
            await purchase.refresh()
            guard purchase.unlocked else {
                error = "A compra não está disponível."
                return
            }
        }
        let context = MuralExtensionContext(tabs: tabs)
        do {
            if words.isEmpty, let note {
                try context.save(note: note, in: session)
            } else {
                let renderer = ImageRenderer(content: WordCloudImage(words: words))
                guard let image = renderer.nsImage, let data = image.tiffRepresentation,
                    let bitmap = NSBitmapImageRep(data: data),
                    let png = bitmap.representation(using: .png, properties: [:])
                else {
                    error = "Não foi possível gerar a imagem."
                    return
                }
                let text = note ?? words.map { "\($0.word): \($0.weight)" }.joined(separator: "\n")
                try await context.save(png: png, note: text, in: session)
            }
            savedMessage = "Guardado no mural “\(session.title)”."
            AccessibilityNotification.Announcement(savedMessage ?? "").post()
        } catch {
            self.error = error.localizedDescription
        }
    }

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
            let report = try await MuralExtensionContext(tabs: tabs).collect(
                scope: authorization.scope, selected: authorization.selectedIDs
            ) { texts in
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
            AccessibilityNotification.Announcement(
                words.isEmpty ? "Extensão concluída." : "Extensão concluída: \(words.count) palavras."
            ).post()
            if !report.exclusions.isEmpty {
                notice = "Ficaram de fora os murais que não puderam ser lidos:\n" + report.exclusions.joined(separator: "\n")
            }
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
            self.error = Task.isCancelled ? MuralExtensionConnection.Failure.cancelled.localizedDescription : error.localizedDescription
        }
    }
}
