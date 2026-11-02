import AppKit
import MuralEditorKit
import SwiftUI

/// Editor do Mural: app auxiliar que vai dentro do pacote do Mural (`Contents/Helpers`), com ícone, nome e menus próprios, e o
/// próprio contêiner da sandbox. Hospeda o editor de texto do pacote `MuralEditorKit`, com os serviços que cabem nele
/// (`HelperEditorServices`).
///
/// Uma `Window` só: fechar a janela encerra o auxiliar (com texto, a janela pergunta antes), sem mexer no Mural.
@main
struct EditorApp: App {
    @NSApplicationDelegateAdaptor(EditorAppDelegate.self) private var appDelegate
    @State private var session = TextEditorSession.shared
    @State private var services = HelperEditorServices()

    var body: some Scene {
        Window("Editor do Mural", id: TextEditorWindow.sceneID) {
            TextEditorView(session: session, title: "Editor do Mural")
                .environment(\.editorServices, services)
        }
        .defaultSize(width: 720, height: 520)
        .windowResizability(.contentSize)
        // A janela nunca volta sozinha: o texto não é guardado, e um editor vazio restaurado não serve para nada.
        .restorationBehavior(.disabled)
        .commands {
            EditorCommands(session: session)
        }
    }
}

/// Os menus do auxiliar: Arquivo com Novo e "Colar no Mural…" (⌘↩), e Fechar do sistema; Editar com os itens padrão, as
/// formatações e Inserir; Formatar com negrito e itálico.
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

/// Pergunta antes de perder o texto: ao sair (⌘Q) e ao começar um texto novo. Fechar a janela já pergunta pela própria janela.
final class EditorAppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard TextEditorSession.shared.shouldAskBeforeQuit else { return .terminateNow }
        return Self.confirmDiscard(message: "Sair do Editor do Mural descarta o texto.") ? .terminateNow : .terminateCancel
    }

    /// Novo: com texto, pergunta se descarta; vazio, não faz nada.
    static func startOver(_ session: TextEditorSession) {
        guard !session.document.isEmpty else { return }
        guard confirmDiscard(message: "O texto atual não fica guardado.") else { return }
        session.document.clear()
    }

    private static func confirmDiscard(message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Descartar o texto?"
        alert.informativeText = message
        alert.addButton(withTitle: "Descartar").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancelar")
        return alert.runModal() == .alertFirstButtonReturn
    }
}
