import AppKit
import Foundation
import MuralEditorKit
import OSLog
import Observation

#if DEBUG
import CloudKit
#endif

/// Janelas de mural abertas, para que sair do app (⌘Q, logout, reinício) espere a
/// gravação de todas. Guarda referências fracas: uma janela fechada sai sozinha.
///
/// É observável só no que importa a quem acompanha as janelas (as capas dos murais): abrir ou fechar uma sessão
/// (`entries`, lido por `live`). O resto é estado interno.
@MainActor
@Observable
final class OpenBoardSessions {
    static let shared = OpenBoardSessions()

    private struct Entry {
        weak var session: BoardWindowSession?
    }

    private var entries: [ObjectIdentifier: Entry] = [:]
    // Uma janela fechada não pode ser a única dona de texto que não pôde ser gravado.
    @ObservationIgnored private var retainedDraftSessions: [ObjectIdentifier: BoardWindowSession] = [:]

    /// Chamado a cada sessão que se registra (toda sessão de janela se registra ao carregar, qualquer que seja quem a criou). A
    /// sincronização com o iCloud o usa para ouvir as gravações sem que a sessão a conheça. Um só ouvinte: o do controlador do app.
    @ObservationIgnored var onRegister: (@MainActor (BoardWindowSession) -> Void)?

    func register(_ session: BoardWindowSession) {
        entries[ObjectIdentifier(session)] = Entry(session: session)
        onRegister?(session)
    }

    func unregister(_ session: BoardWindowSession) {
        if !session.noteDrafts.isEmpty {
            retainedDraftSessions[ObjectIdentifier(session)] = session
        } else {
            retainedDraftSessions.removeValue(forKey: ObjectIdentifier(session))
        }
        entries.removeValue(forKey: ObjectIdentifier(session))
    }

    func retainDraftsDuringClose(_ session: BoardWindowSession) {
        if !session.noteDrafts.isEmpty { retainedDraftSessions[ObjectIdentifier(session)] = session }
    }

    var retainedDrafts: [BoardWindowSession] {
        retainedDraftSessions.values.sorted { $0.title < $1.title }
    }

    var sessionsWithUnwrittenDrafts: [BoardWindowSession] {
        let open = live
        let openIDs = Set(open.map(ObjectIdentifier.init))
        return (open + retainedDrafts.filter { !openIDs.contains(ObjectIdentifier($0)) })
            .filter { !$0.noteDrafts.isEmpty }
    }

    var unwrittenDraftText: String? {
        let texts = sessionsWithUnwrittenDrafts.compactMap { session in
            session.allNoteDraftText.map { "\(session.title)\n\n\($0)" }
        }
        return texts.isEmpty ? nil : texts.joined(separator: "\n\n---\n\n")
    }

    struct DraftSnapshot: Equatable {
        let drafts: [ObjectIdentifier: [UUID: NoteDraft]]
    }

    var draftSnapshot: DraftSnapshot {
        DraftSnapshot(
            drafts: Dictionary(
                uniqueKeysWithValues: sessionsWithUnwrittenDrafts.map {
                    (ObjectIdentifier($0), $0.noteDrafts)
                }))
    }

    var closedDraftSnapshot: DraftSnapshot {
        let openIDs = Set(live.map(ObjectIdentifier.init))
        return DraftSnapshot(
            drafts: Dictionary(
                uniqueKeysWithValues:
                    retainedDrafts
                    .filter { !openIDs.contains(ObjectIdentifier($0)) && !$0.noteDrafts.isEmpty }
                    .map { (ObjectIdentifier($0), $0.noteDrafts) }))
    }

    func discardRetainedDrafts(_ snapshot: DraftSnapshot) {
        let current = closedDraftSnapshot
        for (id, drafts) in snapshot.drafts where current.drafts[id] == drafts {
            retainedDraftSessions.removeValue(forKey: id)
        }
    }

    func reviewRetainedDrafts() {
        let snapshot = closedDraftSnapshot
        guard !snapshot.drafts.isEmpty else {
            let alert = NSAlert()
            alert.messageText = String(localized: "Nenhum rascunho de janela fechada", comment: "Título de um alerta")
            alert.informativeText = String(
                localized: "Os rascunhos das janelas abertas aparecem no próprio mural.", comment: "Texto de um alerta")
            alert.runModal()
            return
        }
        let alert = NSAlert()
        alert.messageText = String(localized: "Rascunhos de janelas fechadas", comment: "Título de um alerta")
        alert.informativeText =
            String(
                localized: "Há rascunhos que não puderam ser gravados. Eles ficam disponíveis somente enquanto o Buvard estiver aberto.",
                comment: "Texto de um alerta")
        alert.addButton(withTitle: String(localized: "Copiar Tudo", comment: "Botão de um alerta"))
        // Esc fecha o aviso sem descartar nada.
        alert.addButton(withTitle: String(localized: "Fechar", comment: "Botão de um alerta")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: String(localized: "Descartar…", comment: "Botão de um alerta"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let text = retainedDrafts.filter { snapshot.drafts[ObjectIdentifier($0)] == $0.noteDrafts }.compactMap { session in
                session.allNoteDraftText.map { "\(session.title)\n\n\($0)" }
            }.joined(separator: "\n\n---\n\n")
            NSPasteboard.general.clearContents()
            if text.isEmpty || !NSPasteboard.general.setString(text, forType: .string) {
                Self.showCopyFailure()
            }
        case .alertThirdButtonReturn:
            let confirmation = NSAlert()
            confirmation.alertStyle = .warning
            confirmation.messageText = String(localized: "Descartar os rascunhos?", comment: "Título de um alerta")
            confirmation.informativeText = String(
                localized: "Os textos das janelas fechadas serão perdidos.", comment: "Texto de um alerta")
            confirmation.addButton(withTitle: String(localized: "Cancelar", comment: "Botão de um alerta"))
            confirmation.addButton(withTitle: String(localized: "Descartar", comment: "Botão de um alerta"))
            if confirmation.runModal() == .alertSecondButtonReturn { discardRetainedDrafts(snapshot) }
        default: break
        }
    }

    static func showCopyFailure() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Não foi possível copiar os rascunhos", comment: "Título de um alerta")
        alert.informativeText = String(
            localized: "Os rascunhos continuam disponíveis enquanto o Buvard estiver aberto.", comment: "Texto de um alerta")
        alert.runModal()
    }

    var live: [BoardWindowSession] {
        entries.values.compactMap(\.session)
    }

    /// Grava todas as janelas abertas e devolve os títulos que não puderam ser salvos
    /// dentro do prazo (falha de gravação ou gravação ainda presa).
    func flushAll(timeout: Duration) async -> [String] {
        var sessions = live
        guard !sessions.isEmpty else { return [] }
        let flush = Task { @MainActor in
            // A primeira passagem inclui rascunhos ainda fora do modelo. Mantém as sessões que fecharem durante a espera.
            var targets = sessions
            for _ in 0..<3 {
                let flushes = targets.map { session in
                    Task { @MainActor in await session.flushAndPrepareToLeave() }
                }
                for flush in flushes { await flush.value }
                let known = Set(sessions.map(ObjectIdentifier.init))
                let opened = live.filter { !known.contains(ObjectIdentifier($0)) }
                targets = sessions.filter { !$0.isClosed && !$0.autosaveFailed && $0.hasUnsavedChanges } + opened
                sessions += opened
                if targets.isEmpty { break }
            }
        }
        let finished = await Self.wait(for: flush, timeout: timeout)
        return sessions.filter { !finished || $0.hasUnsavedChanges }.map(\.title)
    }

    /// A saída do app foi confirmada: acaba o histórico de desfazer de cada janela e espera, até o prazo, a limpeza dos arquivos
    /// dos cartões apagados que ele segurava. Fica depois da confirmação, e não na gravação (`flushAll`), para uma saída cancelada
    /// manter o desfazer e os arquivos. Uma gravação presa segura a limpeza dela além do prazo: o arquivo fica no pacote e sai na
    /// varredura da próxima abertura do mural.
    func endUndoHistories(timeout: Duration) async {
        let cleanups = live.compactMap { $0.endUndoHistory() }
        guard !cleanups.isEmpty else { return }
        let all = Task { @MainActor in
            for cleanup in cleanups { await cleanup.value }
        }
        _ = await Self.wait(for: all, timeout: timeout)
    }

    /// Espera a tarefa ou o prazo, o que vier primeiro, sem esperar a tarefa depois do prazo.
    private static func wait(for task: Task<Void, Never>, timeout: Duration) async -> Bool {
        let gate = OnceGate()
        return await withCheckedContinuation { continuation in
            Task { @MainActor in
                await task.value
                if gate.open() { continuation.resume(returning: true) }
            }
            Task { @MainActor in
                do { try await Task.sleep(for: timeout) } catch { return }
                if gate.open() { continuation.resume(returning: false) }
            }
        }
    }
}

@MainActor
private final class OnceGate {
    private var isOpen = true

    /// Devolve `true` só na primeira chamada.
    func open() -> Bool {
        guard isOpen else { return false }
        isOpen = false
        return true
    }
}

/// Abre a janela do Buvard de fora de uma view: o delegate do app não tem `openWindow`.
/// `MuralCommands`, que existe mesmo sem janelas, registra aqui a ação do SwiftUI.
@MainActor
final class MainWindowOpener {
    static let shared = MainWindowOpener()

    private var action: (@MainActor () -> Void)?

    func register(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    /// Devolve `false` quando ainda não há ação registrada.
    @discardableResult
    func open() -> Bool {
        guard let action else { return false }
        action()
        return true
    }
}

/// Os murais (`.buvard`, ou `.mural` antigos) que o Finder manda abrir chegam ao delegate do app, que não conhece as abas: a
/// montagem do app registra aqui quem os recebe, antes do primeiro evento do sistema.
@MainActor
final class PackageOpenRouter {
    static let shared = PackageOpenRouter()

    var deliver: (([URL]) -> Void)?
}

/// Segura o término do app até as janelas de mural gravarem e abre a janela quando o app é aberto,
/// menos pelo início de sessão: aí o app fica só na barra de menus, sem janela e fora do Dock.
@MainActor
final class MuralAppDelegate: NSObject, NSApplicationDelegate {
    var openSessions = OpenBoardSessions.shared
    var windowOpener = MainWindowOpener.shared
    var packageRouter = PackageOpenRouter.shared
    private static let openLog = Logger(subsystem: "com.joaocosta.Mural", category: "AbrirArquivos")
    var flushTimeout: Duration = .seconds(10)
    /// Quanto a saída espera a limpeza dos arquivos que o desfazer segurava, depois de confirmada. É curta: só apaga arquivos.
    var undoCleanupTimeout: Duration = .seconds(2)
    /// Espera a restauração de janelas do macOS antes de conferir se alguma abriu.
    var launchWindowCheckDelay: Duration = .milliseconds(800)
    /// O evento de Apple que abriu o app; trocado nos testes para simular o início de sessão.
    var currentAppleEvent: @MainActor () -> NSAppleEventDescriptor? = { NSAppleEventManager.shared().currentAppleEvent }
    /// Avisa o Dock: `false` sem janela de mural (o app fica só na barra de menus), `true` com ela.
    var dockPresence: @MainActor (Bool) -> Void = { $0 ? DockPresence.windowDidAppear() : DockPresence.noWindow() }
    /// Resposta ao AppKit; trocada nos testes para não encerrar o processo de teste.
    var reply: @MainActor (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) }
    /// Pergunta o que fazer quando algo não foi salvo. `true` sai mesmo assim.
    var confirmQuitWithUnsavedBoards: @MainActor ([String]) -> Bool = MuralAppDelegate.askToQuitAnyway
    var confirmQuitWithDrafts: @MainActor (String?) -> Bool = MuralAppDelegate.askAboutDrafts
    /// O editor de texto: com texto nele, sair pergunta antes, porque o texto só está na memória.
    var textEditor = TextEditorSession.shared
    /// Pergunta se descarta o texto do editor para sair. `true` sai.
    var confirmQuitWithEditorText: @MainActor () -> Bool = MuralAppDelegate.askToDiscardEditorText
    /// Há alguma janela do app aberta (inclusive minimizada)?
    var hasOpenWindow: @MainActor () -> Bool = {
        NSApp.windows.contains { ($0.isVisible || $0.isMiniaturized) && $0.canBecomeMain }
    }
    /// Chegou um endereço do Editor do Buvard no lançamento; trocado nos testes.
    var launchedForEditorDraft: @MainActor () async -> Bool = {
        await EditorDraftInbox.shared.waitUntilIdle()
        return EditorDraftInbox.shared.hasReceivedDraft
    }
    /// O controlador da sincronização com o iCloud; `nil` com ela desligada (então o app não faz nada a mais por causa dela).
    #if DEBUG
    var cloudSync: @MainActor () -> CloudSyncController? = { CloudSyncController.current }
    #endif
    private var isTerminating = false

    /// As abas são do próprio app (`MuralWindowView`), como no Safari: sem isso, com a preferência do
    /// sistema "Preferir abas: sempre", o macOS juntaria janelas numa barra de abas própria.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        // Antes da primeira janela: com a aparência fixada em clara ou escura, nada aparece na outra antes de trocar.
        AppAppearance.apply(AppAppearance.stored(in: AppearancePreferences.store))
        // Antes do fim do lançamento, para pegar também o endereço do Editor do Buvard que abriu o app.
        EditorDraftInbox.shared.install()
        KeyboardNavigation.shared.start()
    }

    /// A cena do mural não abre a janela sozinha no lançamento (`.defaultLaunchBehavior(.suppressed)`), e o estado
    /// salvo pode não ter nenhuma janela restaurável (sessões de teste, janelas fechadas). Depois da restauração, sem
    /// nenhuma janela, abre a janela com a lista de murais.
    ///
    /// Aberto pelo início de sessão, não abre: o Buvard fica só com o ícone da barra de menus e sai do Dock. Se a
    /// restauração do macOS já trouxe uma janela, o Dock fica como está, porque há janela.
    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // O iCloud de verdade avisa por notificação remota quando o que está lá muda. O iCloud falso não envia nenhuma.
        if cloudSync()?.mode == .cloudKit { NSApplication.shared.registerForRemoteNotifications() }
        #endif
        if LaunchContext.isLoginItemLaunch(currentAppleEvent()) {
            if !hasOpenWindow() { dockPresence(false) }
            return
        }
        let delay = launchWindowCheckDelay
        Task { @MainActor in
            do { try await Task.sleep(for: delay) } catch { return }
            // Aberto pelo "Colar no Mural…" do Editor do Buvard: só a galeria aparece, sem a janela dos murais atrás dela. Depois do
            // colar o app fica sem janela, com o ícone do Dock e o da barra de menus para abrir os murais.
            guard await !launchedForEditorDraft() else { return }
            openWindowIfNeeded()
        }
    }

    /// A pessoa pode ter mudado "Abrir ao Iniciar Sessão" nos Ajustes do Sistema enquanto o app estava em segundo
    /// plano: o item do menu do app relê o estado ao voltar.
    ///
    /// Ao ativar o app, busca também o que mudou no iCloud enquanto ele estava em segundo plano (sem sincronização, nada).
    func applicationDidBecomeActive(_ notification: Notification) {
        LoginItemModel.shared.refresh()
        // A conta da App Store pode ter trocado lá fora: só uma pergunta nova mostra isso.
        if LaunchConfiguration.shouldCheckPurchaseAtLaunch { Task { await SupporterStatus.shared.refresh() } }
        #if DEBUG
        guard let sync = cloudSync() else { return }
        Task { @MainActor in await sync.fetch() }
        #endif
    }

    #if DEBUG
    /// O iCloud avisou que há mudança: busca.
    func application(_ application: NSApplication, didReceiveRemoteNotification userInfo: [String: Any]) {
        guard let sync = cloudSync() else { return }
        Task { @MainActor in await sync.fetch() }
    }

    /// A pessoa abriu o link de um convite do iCloud: o controlador o aceita e abre o mural numa aba (sem sincronização, nada).
    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        guard let sync = cloudSync() else { return }
        Task { @MainActor in await sync.acceptShare(metadata) }
    }
    #endif

    /// Clique no ícone do Dock sem janelas abertas, ou abrir o app pelo Finder ou pelo Spotlight enquanto ele roda só
    /// na barra de menus: abre a janela.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag, !hasOpenWindow() else { return true }
        return !windowOpener.open()
    }

    /// O Finder (ou o Dock) manda abrir arquivos. Vários selecionados chegam juntos num pedido só, com o app aberto ou fechado.
    /// Aqui, e não no `onOpenURL` da janela: aquele só existia na janela principal já montada (com o app fechado o arquivo podia
    /// se perder) e cada arquivo virava uma importação solta, com o próprio aviso.
    func application(_ application: NSApplication, open urls: [URL]) {
        let packages = urls.filter { $0.isFileURL && ["buvard", "mural"].contains($0.pathExtension.lowercased()) }
        Self.openLog.notice("Abrir arquivos: \(urls.count, privacy: .public) recebidos, \(packages.count, privacy: .public) murais")
        guard !packages.isEmpty else { return }
        packageRouter.deliver?(packages)
    }

    func openWindowIfNeeded() {
        guard !hasOpenWindow() else { return }
        windowOpener.open()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Um segundo ⌘Q entre a resposta "não sai" e a pergunta abriria outra pergunta depois desta.
        guard !quitQuestionPending else { return .terminateCancel }
        // Enquanto `.terminateLater` está em curso, nunca limpa `confirmedQuit` nem abre `NSAlert.runModal()`.
        guard !isTerminating else { return .terminateLater }
        let confirmed = confirmedQuit
        confirmedQuit = nil
        // A saída já confirmada vem de uma pergunta de agora há pouco, na mesma tentativa: não pergunta do editor de novo.
        if confirmed == nil, textEditor.shouldAskBeforeQuit, !confirmQuitWithEditorText() { return .terminateCancel }
        guard !openSessions.live.isEmpty || !openSessions.retainedDrafts.isEmpty else { return .terminateNow }
        isTerminating = true
        Task { @MainActor in
            defer { isTerminating = false }
            let unsaved = await openSessions.flushAll(timeout: flushTimeout)
            let snapshot = openSessions.draftSnapshot
            let atStake = !snapshot.drafts.isEmpty || !unsaved.isEmpty
            if atStake, confirmed.map({ $0.snapshot != snapshot || !Set(unsaved).isSubset(of: $0.unsaved) }) ?? true {
                // Responde "não sai" antes de perguntar, e a pergunta abre na volta seguinte, no modo padrão do laço: fora da
                // espera do `.terminateLater`. Um pedido do sistema (desligar, reiniciar) com tudo gravado não chega aqui.
                quitQuestionPending = true
                reply(false)
                RunLoop.main.perform(inModes: [.default]) {
                    MainActor.assumeIsolated { self.askBeforeQuitting(unsaved: unsaved) }
                }
                return
            }
            // Só agora a saída é certa: o desfazer acaba e os arquivos dos cartões apagados saem do pacote.
            await openSessions.endUndoHistories(timeout: undoCleanupTimeout)
            reply(true)
        }
        return .terminateLater
    }

    /// A resposta "sair", com o que estava em jogo quando a pessoa respondeu. O pedido de saída seguinte sai sem perguntar,
    /// a não ser que os rascunhos tenham mudado ou haja mural novo sem gravar.
    private struct QuitDecision {
        let snapshot: OpenBoardSessions.DraftSnapshot
        let unsaved: [String]
    }
    private var confirmedQuit: QuitDecision?
    /// Respondeu "não sai" e a pergunta ainda não acabou.
    private var quitQuestionPending = false
    /// Pede a saída de novo na volta seguinte do laço principal; trocado nos testes para não encerrar o processo de teste.
    var requestTermination: @MainActor () -> Void = {
        NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
    }

    private func askBeforeQuitting(unsaved: [String]) {
        defer { quitQuestionPending = false }
        while true {
            let snapshot = openSessions.draftSnapshot
            if !snapshot.drafts.isEmpty && !confirmQuitWithDrafts(openSessions.unwrittenDraftText) { return }
            if !unsaved.isEmpty && !confirmQuitWithUnsavedBoards(unsaved) { return }
            // Os rascunhos mudaram durante a pergunta: a resposta valia para os de antes.
            guard snapshot == openSessions.draftSnapshot else { continue }
            confirmedQuit = QuitDecision(snapshot: snapshot, unsaved: unsaved)
            quitQuestionPending = false
            requestTermination()
            return
        }
    }

    private static func askAboutDrafts(_ text: String?) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Há rascunhos que não foram gravados", comment: "Título de um alerta")
        alert.informativeText =
            String(
                localized: "Os textos estão somente na memória e serão perdidos se o Buvard for encerrado. Copie e revise antes de sair.",
                comment: "Texto de um alerta")
        alert.addButton(withTitle: String(localized: "Cancelar", comment: "Botão de um alerta"))
        alert.addButton(withTitle: String(localized: "Copiar e Revisar", comment: "Botão de um alerta"))
        alert.addButton(withTitle: String(localized: "Sair e Perder Rascunhos", comment: "Botão de um alerta"))
        MuralAppDelegate.activateForQuitPrompt()
        switch alert.runModal() {
        case .alertSecondButtonReturn:
            if let text {
                NSPasteboard.general.clearContents()
                if !NSPasteboard.general.setString(text, forType: .string) {
                    OpenBoardSessions.showCopyFailure()
                }
            } else {
                OpenBoardSessions.showCopyFailure()
            }
            return false
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    private static func askToDiscardEditorText() -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Descartar o texto?", comment: "Título de um alerta")
        alert.informativeText = String(
            localized: "O texto do editor só está na memória e será perdido se o Buvard for encerrado.", comment: "Texto de um alerta")
        alert.addButton(withTitle: String(localized: "Cancelar", comment: "Botão de um alerta"))
        alert.addButton(withTitle: String(localized: "Descartar", comment: "Botão de um alerta"))
        MuralAppDelegate.activateForQuitPrompt()
        return alert.runModal() == .alertSecondButtonReturn
    }

    private static func askToQuitAnyway(_ titles: [String]) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Não foi possível salvar todas as alterações", comment: "Título de um alerta")
        alert.informativeText =
            String(
                localized:
                    "Alterações em \(titles.joined(separator: ", ")) ainda não foram gravadas. Sair agora pode perder essas alterações.",
                comment: "Texto do alerta ao sair com gravação pendente: o valor é a lista de títulos dos murais, separados por vírgula")
        alert.addButton(withTitle: String(localized: "Cancelar", comment: "Botão de um alerta"))
        alert.addButton(withTitle: String(localized: "Sair Mesmo Assim", comment: "Botão de um alerta"))
        MuralAppDelegate.activateForQuitPrompt()
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// A saída pode vir de quem não ativa o app (o painel da barra de menus): sem ativá-lo, o aviso abre atrás de outros apps e
    /// parece que "Sair" não funcionou. Só aqui, e não no botão que pede para sair, para o app não passar à frente (nem trocar
    /// de Space) quando nada precisa de confirmação.
    private static func activateForQuitPrompt() {
        NSApp.activate()
    }
}
