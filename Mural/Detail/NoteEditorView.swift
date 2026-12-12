import AppKit
import Carbon.HIToolbox
import MuralEditorKit
import MuralKit
import StretchTextUI
import SwiftUI

/// Edição da nota na própria página: título num campo e corpo em Markdown, na fonte do editor (a mesma
/// do editor de texto). O menu Formatar aplica os mesmos estilos da barra do editor (⌘B, ⌘I, títulos,
/// listas, bloco de código, link…), e Enter e Tab continuam e recuam as listas.
///
/// O texto vai para o rascunho da sessão a cada mudança e só entra no mural ao
/// concluir, ao sair da página ou ao fechar a janela.
struct NoteEditorView: View {
    let itemID: UUID
    let session: BoardWindowSession

    @State private var draft: NoteDraft
    @State private var controller = NoteBodyEditorController()
    @State private var keyMonitor: Any?
    /// A folha do link está aberta (⌘K ou Formatar › Link…).
    @State private var isAskingLink = false
    /// O corpo como é escrito ou formatado; qualquer mudança no texto volta a "Markdown".
    @State private var mode = MarkdownEditorMode.markdown
    @FocusState private var titleFocused: Bool
    @AppStorage(EditorFontDesign.storageKey, store: EditorFontPreferences.store) private var fontDesign = EditorFontDesign.system
    @AppStorage(EditorFontSize.storageKey, store: EditorFontPreferences.store) private var fontSize = EditorFontSize.regular
    @Environment(\.detailTextScale) private var textScale
    @Environment(\.readingComfort) private var comfort

    init(itemID: UUID, session: BoardWindowSession) {
        self.itemID = itemID
        self.session = session
        _draft = State(initialValue: session.noteDraft(for: itemID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Título", text: $draft.title, axis: .vertical)
                .lineLimit(1...3)
                .textFieldStyle(.plain)
                .font(.detail(.largeTitle, weight: .bold, scale: textScale))
                .accessibilityAddTraits(.isHeader)
                .focused($titleFocused)
                .onSubmit { controller.focus() }
            MarkdownModePicker(mode: $mode, identifier: "note-editor-mode")
            ZStack {
                // O campo fica montado por baixo da prévia (desfazer e seleção sobrevivem), mudo para o mouse e para a leitura de tela.
                NoteBodyEditor(
                    text: $draft.text, controller: controller, fonts: EditorFonts(design: fontDesign, size: fontSize, scale: textScale),
                    onImages: receiveImages, onEscape: { session.finishEditing() }
                )
                .opacity(mode == .formatted ? 0 : 1)
                .allowsHitTesting(mode == .markdown)
                .accessibilityHidden(mode == .formatted)
                if mode == .formatted { preview }
            }
            Text("Markdown: # título, - lista, - [ ] tarefa, > citação, **negrito**, ==marca==; tudo no menu Formatar. Imagem: ⌘V.")
                .font(.detail(.footnote, scale: textScale))
                .foregroundStyle(.secondary)
        }
        .focusedSceneValue(
            \.markdownFormatting,
            controller.isFirstResponder && mode == .markdown
                ? MarkdownFormattingAction(perform: controller.perform, requestLink: { isAskingLink = true }) : nil
        )
        // Com texto selecionado, ele vira o texto do link; sem seleção, entra um link com o nome do site.
        .sheet(isPresented: $isAskingLink) {
            LinkInsertSheet(
                title: controller.wrapsSelectionInLink
                    ? String(localized: "Transformar em link", comment: "Título da folha que cria um link a partir do texto selecionado")
                    : String(localized: "Inserir link", comment: "Título da folha que insere um link na nota")
            ) { urls in
                if let url = urls.first { controller.perform(.link(url)) }
            }
        }
        .onChange(of: draft) { _, newDraft in
            session.setNoteDraft(newDraft, for: itemID)
        }
        .onChange(of: itemID) {
            installPasteMonitor()
        }
        .onChange(of: draft.text) { mode = .markdown }
        .onChange(of: mode) { _, newMode in
            // O campo é do AppKit e continua montado por baixo da prévia: o `accessibilityHidden` do SwiftUI não chega a ele, e ele
            // ainda seria o primeiro respondedor. Sem edição e fora da leitura de tela, Delete, ⌘V e ⌘B não mexem no texto invisível
            // (Esc segue concluindo a edição).
            let isPreviewing = newMode == .formatted
            controller.textView?.isEditable = !isPreviewing
            controller.textView?.setAccessibilityHidden(isPreviewing)
            controller.textView?.enclosingScrollView?.setAccessibilityHidden(isPreviewing)
            if !isPreviewing { controller.focus() }
        }
        .onKeyPress(.escape) {
            session.finishEditing()
            return .handled
        }
        .onAppear {
            focusFirstField()
            installPasteMonitor()
        }
        .onDisappear(perform: removePasteMonitor)
    }

    /// O corpo formatado como na página de leitura, mas sem dobra (o rascunho inteiro, como está) e só para ler.
    private var preview: some View {
        let item = session.model?.item(id: itemID) ?? BoardItem(kind: .text, title: "")
        return ScrollView {
            MarkdownPreview(text: draft.text)
                .stretchMarkdownStyle(.notePage(scale: textScale, design: comfort.fontDesign))
                .lineSpacing(comfort.lineSpacing.noteSpacing * textScale)
                .stretchMarkdownImage {
                    NoteImageView(image: $0, item: item, model: session.model, maxPixelSize: 1600, session: nil)
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("note-editor-preview")
    }

    /// Nota nova começa pelo título; nota existente, pelo fim do corpo.
    private func focusFirstField() {
        if draft.title.isEmpty && draft.text.isEmpty {
            // No `onAppear` a página ainda está entrando e o campo recusa o foco: o pedido vai na volta seguinte.
            Task { @MainActor in titleFocused = true }
        } else {
            controller.focus(atEnd: true)
        }
    }

    /// Grava as imagens coladas e troca cada marcador pela linha final (ou o remove se falhou).
    private func receiveImages(_ pending: [(token: UUID, source: NoteImagePaste.Source)]) {
        guard !pending.isEmpty else { return }
        let session = session
        let itemID = itemID
        let controller = controller
        Task {
            let attachments = await session.prepareNoteImages(pending.map(\.source), for: itemID)
            for (index, entry) in pending.enumerated() {
                let markdown =
                    attachments.indices.contains(index) ? attachments[index].map { NoteImageMarkup.line(fileName: $0.fileName) } ?? "" : ""
                if !controller.replacePending(entry.token, with: markdown) {
                    session.replacePendingImage(entry.token, with: markdown, in: itemID)
                }
            }
        }
    }

    /// ⌘V com uma imagem na área de transferência e o cursor fora do corpo (no título, ou em texto
    /// nenhum depois de um clique na página): a imagem vai para o fim do corpo, não para um cartão novo.
    private func installPasteMonitor() {
        removePasteMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [controller] event in
            // Só nesta janela e fora do corpo, que cola sozinho; de um campo de texto (o título) a imagem também sai.
            guard Self.isPasteKey(event.keyCode, characters: event.charactersIgnoringModifiers, flags: event.modifierFlags),
                let textView = controller.textView, let window = textView.window, event.window === window,
                textView.isEditable, window.firstResponder !== textView,
                (window.firstResponder as? NSTextView)?.isFieldEditor ?? true,
                let pieces = NoteImagePaste.read(from: .general)
            else { return event }
            receiveImages(controller.appendAtEnd(pieces))
            controller.focus()
            return nil
        }
    }

    static func isPasteKey(_ code: UInt16, characters: String?, flags: NSEvent.ModifierFlags) -> Bool {
        guard flags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else { return false }
        if characters?.lowercased() == "v" { return true }
        return Int(code) == kVK_ANSI_V && characters?.first?.isASCII == false
    }

    private func removePasteMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}
