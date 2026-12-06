import MuralKit
import StretchTextUI
import SwiftUI

/// O conteúdo da janela do editor de texto: o campo de texto, a contagem de palavras e caracteres no canto, a barra de ferramentas e
/// o que se abre para inserir conteúdo (`TextEditorInsertionPresenter`). O texto começa no alto da janela e rola por baixo da barra,
/// onde o vidro dos botões o refrata e ele se dissolve antes deles (`EditorScrollView`).
///
/// Fechar a janela pergunta antes quando há o que perder (`TextEditorSession.closeQuestion`, por `dismissalConfirmationDialog`,
/// que vale para o botão de fechar, ⌘W e o fechamento por código): num app que não guarda o texto, "Descartar" limpa o documento e
/// fecha; num que guarda (`keepsTextOnClose`), só pergunta quando o rascunho guardado não tem tudo. Com o documento vazio, fecha
/// direto. Esc não faz nada.
///
/// O que depende do app (a tira dos cartões, a busca de música, os lembretes) vem do ambiente (`editorServices`).
public struct TextEditorView: View {
    let session: TextEditorSession
    /// O título da janela (o Menu Janela e a leitura de tela o dizem; a barra não o mostra).
    let title: String

    @Environment(\.editorServices) private var injectedServices

    /// O item do botão Inserir que está aberto.
    @State private var insertion: TextEditorInsertion?
    /// O texto como é escrito ou formatado; qualquer mudança no texto volta a "Markdown".
    @State private var mode = MarkdownEditorMode.markdown
    @AppStorage(EditorFontDesign.storageKey, store: EditorFontPreferences.store) private var fontDesign = EditorFontDesign.system
    @AppStorage(EditorFontSize.storageKey, store: EditorFontPreferences.store) private var fontSize = EditorFontSize.regular

    /// - Parameter title: o título já traduzido; sem ele, vale "Editor de texto".
    public init(session: TextEditorSession, title: String? = nil) {
        self.session = session
        self.title =
            title
            ?? String(
                localized: "Editor de texto", bundle: #bundle,
                comment: "Título da janela do editor de texto (lido pela leitura de tela e mostrado no menu Janela).")
    }

    private var services: any EditorServices {
        injectedServices ?? BasicEditorServices.shared
    }

    public var body: some View {
        let document = session.document
        let closeQuestion = session.closeQuestion
        editor(document)
            .frame(minWidth: 640, idealWidth: 1000, maxWidth: .infinity, minHeight: 320, idealHeight: 600, maxHeight: .infinity)
            .overlay(alignment: .bottomTrailing) {
                TextEditorWordCount(document: document)
            }
            // Na barra não cabe: a janela de 1000 pt já manda o Inserir ao "»" com mais um controle ali.
            .overlay(alignment: .bottomLeading) {
                MarkdownModePicker(mode: $mode, identifier: "text-editor-mode")
                    .padding(4)
                    .glassEffect(.regular, in: .capsule)
                    .padding(10)
            }
            .toolbar {
                TextEditorToolbar(
                    actions: actions, formatting: formatting, state: document.formattingState, fontDesign: $fontDesign,
                    fontSize: $fontSize)
            }
            .navigationTitle(title)
            .toolbar(removing: .title)
            .modifier(TextEditorInsertionPresenter(document: document, services: services, request: $insertion))
            .dismissalConfirmationDialog(closeQuestion?.title ?? "", shouldPresent: closeQuestion != nil) {
                Button(closeQuestion?.confirmTitle ?? "", role: .destructive) {
                    if closeQuestion?.discardsText == true { document.clear() }
                }
            } message: {
                if let message = closeQuestion?.message { Text(message) }
            }
            // Com um item de inserir aberto os comandos de menu do editor ficam desligados.
            .focusedSceneValue(\.textEditorActions, insertion == nil ? actions : nil)
            .focusedSceneValue(\.markdownFormatting, insertion == nil && mode == .markdown ? formatting : nil)
            // Vale também no Formatado: é o caminho de volta ao Markdown.
            .focusedSceneValue(\.markdownEditorMode, insertion == nil ? $mode : nil)
            .onChange(of: document.text) { mode = .markdown }
            .onAppear { session.isOpen = true }
            .onDisappear { session.isOpen = false }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(TextEditorWindow.accessibilityIdentifier)
    }

    /// O campo de texto e, por cima dele no modo "Formatado", a prévia. O campo fica montado por baixo (desfazer e seleção
    /// sobrevivem), mudo para o mouse, o teclado e a leitura de tela (`TextEditorBody.isPreviewing`).
    private func editor(_ document: TextEditorDocument) -> some View {
        let fonts = EditorFonts(design: fontDesign, size: fontSize)
        return ZStack {
            TextEditorBody(document: document, fonts: fonts, isPreviewing: mode == .formatted)
                .opacity(mode == .formatted ? 0 : 1)
                .allowsHitTesting(mode == .markdown)
                .ignoresSafeArea(.container, edges: .top)
            if mode == .formatted {
                ScrollView {
                    MarkdownPreview(text: document.text)
                        .stretchMarkdownStyle(.editorPreview(fonts))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .padding(.bottom, TextEditorWordCount.reservedHeight)
                }
                .accessibilityIdentifier("text-editor-preview")
            }
        }
    }

    private var actions: TextEditorActions {
        let document = session.document
        return TextEditorActions(
            applyFormat: { document.applyFormat($0) },
            insert: { insertion = $0 },
            requestPaste: { session.onPasteRequested?() },
            canPaste: session.canRequestPaste,
            canEdit: mode == .markdown,
            insertions: TextEditorInsertion.available(in: services))
    }

    /// As formatações do Markdown, as mesmas da barra e do menu Formatar. "Link…" abre a folha do link, que transforma a seleção em
    /// link ou, sem seleção, insere o cartão do link.
    private var formatting: MarkdownFormattingAction {
        let document = session.document
        return MarkdownFormattingAction(perform: { document.perform($0) }, requestLink: { insertion = .link })
    }
}

/// A contagem de palavras e caracteres, no canto de baixo à direita do editor. Vidro por cima do texto, para ficar legível com ele
/// rolando atrás; só informa, então os cliques passam para o campo. Lê a contagem que o documento refaz na pausa da digitação: só
/// esta etiqueta muda, e não a cada tecla.
struct TextEditorWordCount: View {
    /// A altura que a etiqueta ocupa no canto, para o fim do texto não ficar atrás dela.
    static let reservedHeight: CGFloat = 40

    let document: TextEditorDocument

    var body: some View {
        Text(TextEditorWording.counts(document.counts))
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
