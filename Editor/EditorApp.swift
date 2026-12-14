import AppKit
import MuralEditorKit
import OSLog
import SwiftUI

/// Editor do Buvard: app auxiliar que vai dentro do pacote do Buvard (`Contents/Helpers`), com ícone, nome e menus próprios, e o
/// próprio contêiner da sandbox. Hospeda o editor de texto do pacote `MuralEditorKit`, com os serviços que cabem nele
/// (`HelperEditorServices`). "Colar no Mural…" grava o texto na caixa de saída do grupo e abre `mural://paste?draft=<id>` no Mural
/// que contém o auxiliar (`EditorDraftSender`); a etiqueta do canto diz onde o texto foi colado.
///
/// O texto é guardado sozinho (`EditorAutosave`): volta na abertura seguinte e é gravado a cada mudança, ao fechar a janela e ao sair.
/// Só pergunta antes de fechar ou sair quando o rascunho guardado não tem tudo (`TextEditorSession.closeQuestion`). Por isso o
/// auxiliar também sai quando o Buvard sai (`MuralExitWatcher`), sem perder o que a pessoa escrevia.
///
/// Uma `Window` só: fechar a janela encerra o auxiliar, sem mexer no Mural.
@main
struct EditorApp: App {
    @NSApplicationDelegateAdaptor(EditorAppDelegate.self) private var appDelegate
    @State private var session = TextEditorSession.shared
    @State private var services = HelperEditorServices()
    @State private var sender: EditorDraftSender

    init() {
        let sender = EditorDraftSender(outbox: EditorOutbox.shared(), openURL: MuralLink.open)
        _sender = State(initialValue: sender)
        let session = TextEditorSession.shared
        session.onPasteRequested = { sender.send(session.document) }
        // O texto fica guardado em disco: fechar a janela ou sair só pergunta se o rascunho não tem tudo. O da última vez volta agora, antes
        // de a pessoa escrever; as gravações esperam esse retorno (um editor ainda vazio apagaria o rascunho que ia voltar).
        session.keepsTextOnClose = true
        session.autosave = EditorAutosave.shared
        Task.immediate { _ = await EditorAutosave.shared?.restore(into: session.document) }
        // Rascunhos esquecidos (o Buvard não colou, um dos dois saiu antes) saem depois de um dia.
        Task.detached(priority: .utility) { EditorOutbox.shared()?.sweep() }
    }

    var body: some Scene {
        Window("Editor do Buvard", id: TextEditorWindow.sceneID) {
            TextEditorView(
                session: session,
                title: String(
                    localized: "Editor do Buvard",
                    comment: "Nome do app auxiliar de escrita que vem dentro do Buvard; é o título da janela. Mantenha 'Buvard'.")
            )
            .environment(\.editorServices, services)
            .overlay(alignment: .bottomLeading) {
                DraftStatusLabel(status: sender.status)
            }
            // Acima da faixa do seletor Markdown/Formatado do canto (4 + controle pequeno + 4 + 10 pt) e da etiqueta do envio.
            .overlay(alignment: .bottomLeading) {
                DraftSaveWarning(result: EditorAutosave.shared?.lastSave ?? .notSaved)
                    .padding(.bottom, 40)
            }
            .onChange(of: session.document.text) {
                sender.textDidChange()
                EditorAutosave.shared?.scheduleSave(session.document)
            }
        }
        .defaultSize(width: 1000, height: 600)
        .windowResizability(.contentSize)
        // O sistema não restaura a janela: o conteúdo vem do rascunho próprio (`EditorAutosave`), e ela abre a cada abertura do app.
        .restorationBehavior(.disabled)
        .commands {
            EditorCommands(session: session)
        }
    }
}

/// Os menus do auxiliar: Arquivo com Novo e "Colar no Mural…" (⌘↩), e Fechar do sistema; Editar com os itens padrão, as
/// transformações do texto e Inserir; Formatar com os estilos do Markdown e a fonte do editor (⌘= e ⌘− no tamanho da letra).
struct EditorCommands: Commands {
    let session: TextEditorSession

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Novo") { EditorAppDelegate.startOver(session) }
                .keyboardShortcut("n", modifiers: .command)
        }
        CommandGroup(after: .newItem) {
            TextEditorPasteMenuItem()
        }
        TextEditorMenuCommands(includesPaste: false)
        TextEditorFormatCommands()
        // Sem Livro de Ajuda o menu ficava vazio; a diretriz 5.1.1(i) da App Store pede o link da política dentro do app.
        CommandGroup(replacing: .help) {
            Button("Política de Privacidade") { NSWorkspace.shared.open(AppLinks.privacyPolicy) }
                .accessibilityIdentifier("help-privacy-policy")
            Button("Suporte do Buvard") { NSWorkspace.shared.open(AppLinks.support) }
                .accessibilityIdentifier("help-support")
        }
    }
}

/// O ciclo de vida do auxiliar: guarda o texto antes de sair (⌘Q, janela fechada, Mural fechado) e só pergunta quando o rascunho
/// guardado não tem tudo (⌘Q) ou ao começar um texto novo, que apaga o texto guardado.
final class EditorAppDelegate: NSObject, NSApplicationDelegate {
    private let muralWatcher = MuralExitWatcher()
    /// O Buvard saiu: a saída que vem daí nunca pergunta.
    private var followsMural = false
    /// A pessoa respondeu "Fechar…" à pergunta de sair: a saída seguinte não pergunta de novo.
    private var quitConfirmed = false

    /// A aparência escolhida no Mural (Automática, Clara ou Escura) vale aqui também. Relida ao voltar para a frente: a
    /// pessoa pode ter trocado nos Ajustes do Buvard com o editor aberto atrás.
    func applicationWillFinishLaunching(_ notification: Notification) {
        Self.applyAppearance()
    }

    /// O auxiliar não fica aberto sem o Buvard (regra 2.4.5(iii) da App Store): quando o Buvard sai, ele sai também, pelo caminho
    /// normal de sair (`applicationShouldTerminate`), que guarda o texto.
    func applicationDidFinishLaunching(_ notification: Notification) {
        muralWatcher.start { [weak self] in
            self?.followsMural = true
            // Folhas abertas (a pergunta de sair, o diálogo de fechar a janela) fecham antes: a saída junto com o Buvard (2.4.5(iii))
            // não espera resposta nem depende de o AppKit sair com uma folha aberta. O rascunho é gravado na saída, como sempre.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .abort) } }
            // Agendado para a próxima volta do laço principal, e não chamado daqui: este aviso roda dentro de uma tarefa do ator
            // principal, e o `.terminateLater` espera a gravação num laço aninhado em que a fila principal (serial) não roda outra
            // tarefa até esta acabar. A gravação nunca começaria e o auxiliar ficaria aberto.
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Self.applyAppearance()
    }

    private static func applyAppearance() {
        AppAppearance.apply(AppAppearance.stored(in: AppAppearance.sharedPreferences()))
    }

    /// A pergunta a mostrar depois de responder "não sai" ao sistema (fora do laço da espera da saída).
    private var pendingQuitQuestion: (TextEditorCloseQuestion, NSWindow)?

    /// O texto vai para o disco e só então o sistema pode encerrar o app (`.terminateLater`, respondido depois da gravação): grava,
    /// e só então decide se pergunta, com o resultado desta gravação.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let session = TextEditorSession.shared
        // Pode perguntar só quem pediu para sair com a janela aberta (na tela, no Dock ou escondida com o app). A saída junto com o
        // Buvard, a já confirmada e a que vem do fechamento da janela (já fora da tela, e o diálogo de fechar já perguntou) não
        // perguntam.
        let systemQuit = Self.quitComesFromTheSystem
        let window =
            followsMural || quitConfirmed
            ? nil : NSApp.windows.first { $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized || NSApp.isHidden) }
        MuralExitWatcher.logger.notice("Preparando a saída do auxiliar (pedido do sistema: \(systemQuit))")
        Task {
            let result = await session.autosave?.saveNow(session.document) ?? .notSaved
            // A decisão sai desta gravação, não da de até 1 s atrás. O Buvard pode ter saído no meio: então sai sem perguntar.
            // Desligar, reiniciar ou encerrar a sessão do Mac: responder "não sai" cancelaria o desligamento inteiro, e com o texto
            // guardado (só imagens de fora) não vale esse custo. Se o rascunho NÃO pôde ser gravado, pergunta como em qualquer saída.
            var skipsQuestion = false
            if systemQuit, case .imagesLeftOut = result { skipsQuestion = true }
            if let window, !followsMural, !skipsQuestion, !session.document.isEmpty,
                let question = TextEditorWording.closeQuestion(for: result)
            {
                sender.reply(toApplicationShouldTerminate: false)
                pendingQuitQuestion = (question, window)
                // Só no modo padrão do laço: a folha não abre dentro da espera da saída, que acabou de ser respondida.
                perform(#selector(presentPendingQuitQuestion), with: nil, afterDelay: 0)
                return
            }
            switch result {
            case .saved: MuralExitWatcher.logger.notice("O auxiliar sai após concluir a gravação do rascunho")
            case .imagesLeftOut: MuralExitWatcher.logger.notice("O auxiliar sai com imagens fora do rascunho gravado")
            case .notSaved: MuralExitWatcher.logger.error("O auxiliar sai após falha na gravação do rascunho")
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// O motivo que o sistema põe no pedido de saída (`kAEQuitReason`) é desligar, reiniciar ou encerrar a sessão. Um ⌘Q, ou "Sair"
    /// no Dock, não traz motivo.
    private static var quitComesFromTheSystem: Bool {
        guard
            let reason = NSAppleEventManager.shared().currentAppleEvent?
                .attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason))
        else { return false }
        let reasons = [kAEQuitAll, kAEShutDown, kAERestart, kAEReallyLogOut, kAELogOut, kAEShowRestartDialog, kAEShowShutdownDialog]
        return reasons.contains { reason.enumCodeValue == OSType($0) }
    }

    @objc private func presentPendingQuitQuestion() {
        guard let pending = pendingQuitQuestion else { return }
        pendingQuitQuestion = nil
        let (question, window) = pending
        // O Buvard saiu entre a resposta e agora: o pedido de saída dele já está na fila.
        guard !followsMural else { return }
        // Escondido (⌘H) ou em segundo plano: traz o app para a frente, ou a folha abriria atrás das outras janelas.
        NSApp.unhide(nil)
        NSApp.activate()
        // Janela já fechada (app escondido depois de fechá-la): sem janela não há folha, e a pergunta valia para a saída com ela.
        guard window.isVisible || window.isMiniaturized else {
            quitConfirmed = true
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
            return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        // Com outra folha aberta (Inserir, o diálogo de fechar), a pergunta ficaria na fila, invisível: só um aviso sonoro.
        if window.attachedSheet == nil { askBeforeQuitting(question, on: window) } else { NSSound.beep() }
    }

    private func askBeforeQuitting(_ question: TextEditorCloseQuestion, on window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.message ?? ""
        let close = alert.addButton(withTitle: question.confirmTitle)
        close.hasDestructiveAction = true
        // Sem botão padrão: Return não fecha sem ler (HIG, Alerts); Esc cancela.
        close.keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "Cancelar", comment: "Botão que desiste de sair do Editor do Buvard.")).keyEquivalent =
            "\u{1b}"
        alert.beginSheetModal(for: window) { [weak self] response in
            // `.abort` vem do Buvard saindo (folha fechada pelo watcher, que já pediu a saída): nada a fazer aqui.
            guard response == .alertFirstButtonReturn else { return }
            self?.quitConfirmed = true
            NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0)
        }
    }

    /// Novo: com texto, pergunta se descarta (o texto guardado também se vai, porque o documento vazio apaga o rascunho); vazio, não
    /// faz nada.
    static func startOver(_ session: TextEditorSession) {
        guard !session.document.isEmpty, let window = NSApp.mainWindow, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = String(
            localized: "Descartar o texto?",
            comment: "Título da pergunta ao começar um texto novo no Editor do Buvard: o texto atual será apagado.")
        alert.informativeText = String(
            localized: "O texto atual, e o rascunho guardado dele, serão apagados.",
            comment: "Explicação da pergunta ao começar um texto novo no Editor do Buvard.")
        let discard = alert.addButton(
            withTitle: String(localized: "Descartar", comment: "Botão que confirma apagar o texto atual para começar outro."))
        discard.hasDestructiveAction = true
        discard.keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "Cancelar", comment: "Botão que desiste de apagar o texto atual.")).keyEquivalent =
            "\u{1b}"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { session.document.clear() }
        }
    }
}

/// Avisa quando a cópia do Buvard que contém o auxiliar sai. O sistema não manda `didTerminateApplicationNotification` de apps em
/// segundo plano, e o Buvard vira um deles quando fica só na barra de menus (sem janela, política `.accessory`); por isso observa a
/// lista de apps abertos (`runningApplications`). Só avisa quando essa cópia estava aberta e deixou de estar: com o auxiliar aberto
/// sozinho, nada acontece até o Buvard hospedeiro abrir e sair.
@MainActor
final class MuralExitWatcher {
    private static let muralIdentifier = "com.joaocosta.Mural"
    /// O caminho de saída fica no registro do sistema: é o comportamento que a revisão da App Store confere, e sem ele não há como
    /// saber, numa falha, se o aviso da saída do Buvard chegou.
    static let logger = Logger(subsystem: "com.joaocosta.Mural.Editor", category: "Saída")

    private let muralURL = MuralLink.containingMural()
    private var observation: NSKeyValueObservation?
    private var muralWasRunning = false
    private var onExit: (@MainActor () -> Void)?

    func start(onExit: @escaping @MainActor () -> Void) {
        self.onExit = onExit
        let marker = muralURL.flatMap { MuralHostLifecyclePolicy.launchMarker(for: $0) }
        let launchedByHost = marker.map { MuralHostLifecyclePolicy.consumeLaunch(at: $0) } ?? false
        muralWasRunning = isMuralRunning() || launchedByHost
        Self.logger.notice("Acompanhando o Buvard (aberto agora: \(self.muralWasRunning))")
        // A notificação inicial cobre uma saída entre a consulta acima e a inscrição.
        observation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
            Task { @MainActor in self?.runningApplicationsDidChange() }
        }
    }

    private func runningApplicationsDidChange() {
        let isRunning = isMuralRunning()
        let exited = muralWasRunning && !isRunning
        Self.logger.debug("Lista de apps mudou (Buvard aberto: \(isRunning))")
        muralWasRunning = isRunning
        if exited {
            Self.logger.notice("O Buvard saiu: o auxiliar sai também")
            onExit?()
        }
    }

    private func isMuralRunning() -> Bool {
        let murals = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == Self.muralIdentifier && !$0.isTerminated
        }
        // A compilação separada do auxiliar não tem bundle hospedeiro.
        guard let muralURL else { return !murals.isEmpty }
        let bundleURLs = murals.compactMap(\.bundleURL)
        return MuralHostLifecyclePolicy.isHostRunning(muralURL, among: bundleURLs)
    }
}
