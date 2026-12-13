import MuralKit
import StretchTextUI
import SwiftUI
import UniformTypeIdentifiers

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
    @State private var page = EditorPageLayout()
    @State private var sidePreview = false
    @State private var exportFile: EditorMarkdownFile?
    @State private var exporting = false
    @State private var notice: ExportNotice?

    private enum ExportNotice: Identifiable {
        case confirmImages, saved, failed
        var id: Self { self }

        var title: String {
            switch self {
            case .confirmImages: String(localized: "Imagens no Markdown", bundle: #bundle)
            case .saved: String(localized: "Salvar também no mural?", bundle: #bundle)
            case .failed: String(localized: "Não foi possível exportar", bundle: #bundle)
            }
        }
    }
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
                HStack(spacing: 6) {
                    MarkdownModePicker(mode: $mode, identifier: "text-editor-mode")
                    Toggle(isOn: $sidePreview) {
                        Label(String(localized: "Prévia ao lado", bundle: #bundle), systemImage: "rectangle.split.2x1")
                            .labelStyle(.iconOnly)
                    }
                    .toggleStyle(.button)
                    .help(String(localized: "Prévia ao lado", bundle: #bundle))
                    .accessibilityIdentifier("editor-side-preview")
                    .onChange(of: sidePreview) { if sidePreview { mode = .markdown } }
                    EditorPageControls(page: $page)
                }
                .controlSize(.small)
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
            .onChange(of: mode) { if mode == .formatted { sidePreview = false } }
            .fileExporter(
                isPresented: $exporting, document: exportFile,
                contentType: exportFile?.export.contents.images.isEmpty == false ? .folder : .markdown,
                defaultFilename: exportFile?.export.name
            ) { result in
                exportFile = nil
                switch result {
                case .success: notice = .saved
                case .failure: notice = .failed
                }
            } onCancellation: {
                exportFile = nil
            }
            .alert(notice?.title ?? "", item: $notice) { value in
                switch value {
                case .confirmImages:
                    Button(String(localized: "Continuar", bundle: #bundle)) { beginExport() }
                    Button(String(localized: "Cancelar", bundle: #bundle), role: .cancel) {}
                case .saved:
                    Button(String(localized: "Escolher mural…", bundle: #bundle)) { session.onPasteRequested?() }
                    Button(String(localized: "Concluir", bundle: #bundle), role: .cancel) {}
                case .failed:
                    Button(String(localized: "OK", bundle: #bundle), role: .cancel) {}
                }
            } message: { value in
                switch value {
                case .confirmImages:
                    Text(
                        "As imagens podem conter localização e outros metadados. A exportação cria uma pasta com o texto e as imagens.",
                        bundle: #bundle)
                    Text("A largura reduz apenas as cópias exportadas. Imagens animadas mantêm o tamanho original.", bundle: #bundle)
                case .saved:
                    Text("O arquivo Markdown foi salvo. Você pode criar um cartão de texto com o mesmo conteúdo.", bundle: #bundle)
                case .failed:
                    Text("Não foi possível exportar o texto. Confira os anexos e o espaço disponível.", bundle: #bundle)
                }
            }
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

    private func beginExport() {
        let contents = TextEditorDraft.Contents(session.document)
        exportFile = EditorMarkdownFile(EditorMarkdownExport(contents: contents, maxPixelWidth: page.maxPixelWidth))
        exporting = true
    }

    /// A mesma instância do campo mantém seleção e desfazer entre os três modos.
    private func editor(_ document: TextEditorDocument) -> some View {
        let fonts = EditorFonts(design: fontDesign, size: fontSize)
        return HStack(spacing: 0) {
            ZStack {
                TextEditorBody(document: document, fonts: fonts, isPreviewing: mode == .formatted)
                    .frame(maxWidth: CGFloat(page.columnWidth))
                    .frame(maxWidth: .infinity, alignment: page.alignment)
                    .opacity(mode == .formatted ? 0 : 1)
                    .allowsHitTesting(mode == .markdown)
                    .ignoresSafeArea(.container, edges: .top)
                if mode == .formatted {
                    EditorExportPreview(document: document, fonts: fonts, page: page)
                }
            }
            if sidePreview {
                Divider()
                EditorExportPreview(document: document, fonts: fonts, page: page)
            }
        }
    }

    private var actions: TextEditorActions {
        let document = session.document
        return TextEditorActions(
            applyFormat: { document.applyFormat($0) },
            insert: { insertion = $0 },
            exportMarkdown: {
                if document.hasImages { notice = .confirmImages } else { beginExport() }
            },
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
