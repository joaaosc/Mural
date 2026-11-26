import AppKit
import MuralEditorKit
import OSLog
import SwiftUI

/// Editor do Buvard: app auxiliar que vai dentro do pacote do Buvard (`Contents/Helpers`), com ícone, nome e menus próprios, e o
/// próprio contêiner da sandbox. Hospeda o editor de texto do pacote `MuralEditorKit`, com os serviços que cabem nele
/// (`HelperEditorServices`). "Colar no Mural…" grava o texto na caixa de saída do grupo e abre `mural://paste?draft=<id>` no Mural
/// que contém o auxiliar (`EditorDraftSender`); a etiqueta do canto diz onde o texto foi colado.
///
/// O texto é guardado sozinho (`EditorAutosave`): volta na abertura seguinte e é gravado a cada mudança, ao fechar a janela e ao sair,
/// sem perguntar nada. Por isso o auxiliar também sai quando o Buvard sai (`MuralExitWatcher`), sem perder o que a pessoa escrevia.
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
        // O texto fica guardado em disco: fechar a janela ou sair não o perde, então não pergunta. O da última vez volta agora, antes
        // de a pessoa escrever; as gravações esperam esse retorno (um editor ainda vazio apagaria o rascunho que ia voltar).
        session.keepsTextOnClose = true
        Task { _ = await EditorAutosave.shared?.restore(into: session.document) }
        // Rascunhos esquecidos (o Buvard não colou, um dos dois saiu antes) saem depois de um dia.
        Task.detached(priority: .utility) { EditorOutbox.shared()?.sweep() }
    }

    var body: some Scene {
        Window("Editor do Buvard", id: TextEditorWindow.sceneID) {
            TextEditorView(session: session, title: "Editor do Buvard")
                .environment(\.editorServices, services)
                .overlay(alignment: .bottomLeading) {
                    DraftStatusLabel(status: sender.status)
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
    }
}

/// O ciclo de vida do auxiliar: guarda o texto antes de sair (⌘Q, janela fechada, Mural fechado), sem perguntar, e só pergunta ao
/// começar um texto novo, que apaga o texto guardado.
final class EditorAppDelegate: NSObject, NSApplicationDelegate {
    private let muralWatcher = MuralExitWatcher()

    /// A aparência escolhida no Mural (Automática, Clara ou Escura) vale aqui também. Relida ao voltar para a frente: a
    /// pessoa pode ter trocado nos Ajustes do Buvard com o editor aberto atrás.
    func applicationWillFinishLaunching(_ notification: Notification) {
        Self.applyAppearance()
    }

    /// O auxiliar não fica aberto sem o Buvard (regra 2.4.5(iii) da App Store): quando o Buvard sai, ele sai também, pelo caminho
    /// normal de sair (`applicationShouldTerminate`), que guarda o texto.
    func applicationDidFinishLaunching(_ notification: Notification) {
        muralWatcher.start {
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

    /// Sair não pergunta nada: o texto vai para o disco e só então o sistema pode encerrar o app (`.terminateLater`, respondido
    /// depois da gravação). Sem pasta para o rascunho, sai direto.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let autosave = EditorAutosave.shared else { return .terminateNow }
        MuralExitWatcher.logger.notice("Saindo: o rascunho é gravado antes")
        Task {
            await autosave.saveNow(TextEditorSession.shared.document)
            MuralExitWatcher.logger.notice("Rascunho gravado; o auxiliar sai")
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    /// Novo: com texto, pergunta se descarta (o texto guardado também se vai, porque o documento vazio apaga o rascunho); vazio, não
    /// faz nada.
    static func startOver(_ session: TextEditorSession) {
        guard !session.document.isEmpty else { return }
        guard confirmDiscard() else { return }
        session.document.clear()
    }

    private static func confirmDiscard() -> Bool {
        let alert = NSAlert()
        alert.messageText = "Descartar o texto?"
        alert.informativeText = "O texto atual, e o rascunho guardado dele, serão apagados."
        alert.addButton(withTitle: "Descartar").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancelar")
        return alert.runModal() == .alertFirstButtonReturn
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
        muralWasRunning = isMuralRunning()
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
