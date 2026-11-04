import MuralKit
import SwiftUI

/// O conteúdo da janela do editor de texto: o campo de texto, a contagem de palavras no canto, a barra de ferramentas e o que se abre
/// para inserir conteúdo (`TextEditorInsertionPresenter`).
///
/// Fechar a janela com texto pergunta antes (`dismissalConfirmationDialog`, que vale para o botão de fechar, ⌘W e o fechamento
/// por código): "Descartar" limpa o documento e fecha, e o texto não fica guardado entre aberturas. Com o documento vazio, ou num
/// app que guarda o texto sozinho (`TextEditorSession.keepsTextOnClose`), fecha direto. Esc não faz nada.
///
/// O que depende do app (a tira dos cartões, a busca de música, os lembretes) vem do ambiente (`editorServices`).
public struct TextEditorView: View {
    let session: TextEditorSession
    /// O título da janela (o Menu Janela e a leitura de tela o dizem; a barra não o mostra).
    let title: String

    @Environment(\.editorServices) private var injectedServices

    /// O item do botão Inserir que está aberto.
    @State private var insertion: TextEditorInsertion?

    public init(session: TextEditorSession, title: String = "Editor de texto") {
        self.session = session
        self.title = title
    }

    private var services: any EditorServices {
        injectedServices ?? BasicEditorServices.shared
    }

    public var body: some View {
        let document = session.document
        TextEditorBody(document: document)
            .frame(minWidth: 640, idealWidth: 720, maxWidth: .infinity, minHeight: 320, idealHeight: 520, maxHeight: .infinity)
            .overlay(alignment: .bottomTrailing) {
                TextEditorWordCount(count: document.wordCount)
            }
            .toolbar {
                TextEditorToolbar(actions: actions)
            }
            .navigationTitle(title)
            .toolbar(removing: .title)
            .modifier(TextEditorInsertionPresenter(document: document, services: services, request: $insertion))
            .dismissalConfirmationDialog("Descartar o texto?", shouldPresent: session.shouldAskBeforeQuit) {
                Button("Descartar", role: .destructive) { document.clear() }
            }
            // Com um item de inserir aberto os comandos de menu do editor ficam desligados.
            .focusedSceneValue(\.textEditorActions, insertion == nil ? actions : nil)
            .onAppear { session.isOpen = true }
            .onDisappear { session.isOpen = false }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(TextEditorWindow.accessibilityIdentifier)
    }

    private var actions: TextEditorActions {
        let document = session.document
        return TextEditorActions(
            applyFormat: { document.applyFormat($0) },
            applyEmphasis: { document.applyEmphasis($0) },
            insert: { insertion = $0 },
            requestPaste: { session.onPasteRequested?() },
            canPaste: session.canRequestPaste,
            insertions: TextEditorInsertion.available(in: services))
    }
}

/// A contagem de palavras, no canto de baixo à direita do editor. Vidro por cima do texto, para ficar legível com ele rolando atrás;
/// só informa, então os cliques passam para o campo.
struct TextEditorWordCount: View {
    /// A altura que a etiqueta ocupa no canto, para o fim do texto não ficar atrás dela.
    static let reservedHeight: CGFloat = 40

    let count: Int

    var body: some View {
        Text(TextEditorWording.wordCount(count))
            .font(.callout)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .glassEffect(.regular, in: .capsule)
            .padding(10)
            .allowsHitTesting(false)
            .accessibilityIdentifier("text-editor-word-count")
    }
}

#if DEBUG
private struct TextEditorViewSample: View {
    @State private var session: TextEditorSession = {
        let session = TextEditorSession()
        session.document.text = "Visita à obra: medir a parede norte.\n\nPendências:\n- Reboco\n- Pintura"
        return session
    }()

    var body: some View {
        TextEditorView(session: session)
            .frame(width: 720, height: 520)
    }
}

#Preview("Editor de texto, claro") {
    TextEditorViewSample().preferredColorScheme(.light)
}

#Preview("Editor de texto, escuro") {
    TextEditorViewSample().preferredColorScheme(.dark)
}
#endif
