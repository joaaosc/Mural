import AppKit
import MuralKit
import SwiftUI

/// O campo de texto do editor: `EditorTextView` com a ponte dos anexos, ligado ao `TextEditorDocument`, dentro da rolagem que passa
/// por baixo da barra (`EditorScrollView`). A tira dos cartões vem dos serviços do ambiente (`editorServices`); a fonte, da escolha
/// do editor (`EditorFonts`), com o código em mono e os títulos em negrito (`MarkdownSourceStyler`).
struct TextEditorBody: NSViewRepresentable {
    let document: TextEditorDocument
    let fonts: EditorFonts
    /// A prévia formatada está por cima: o campo segue montado (desfazer e seleção sobrevivem), mas sem edição e fora da leitura de tela.
    var isPreviewing = false

    func makeCoordinator() -> Coordinator {
        Coordinator(document: document)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = EditorScrollView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        let textView = EditorTextView.make()
        textView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.setAccessibilityLabel(
            String(
                localized: "Texto do cartão", bundle: #bundle,
                comment: "Nome do campo de texto do editor para a leitura de tela. 'Cartão' é o cartão do mural."))

        context.coordinator.bridge.services = context.environment.resolvedEditorServices
        context.coordinator.fonts = fonts
        textView.font = fonts.body
        context.coordinator.install(in: textView)
        textView.delegate = context.coordinator
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        scrollView.additionalSafeAreaInsets.bottom = TextEditorWordCount.reservedHeight
        context.coordinator.bridge.reload(document.text)
        context.coordinator.restyle()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        let services = context.environment.resolvedEditorServices
        // O que vem de fora (outros serviços, outro documento, texto trocado, outra fonte) refaz o estilo dos trechos; o que se
        // digita já é estilizado em `textDidChange`.
        var needsStyle = false
        if coordinator.bridge.services !== services {
            // Outros serviços: os anexos são redesenhados com a tira deles.
            coordinator.bridge.services = services
            coordinator.bridge.reload(document.text)
            needsStyle = true
        }
        if coordinator.document !== document {
            // Outro documento: a ponte e o colar passam a servi-lo, e o campo mostra o texto dele.
            coordinator.document = document
            if let textView = scrollView.documentView as? EditorTextView { coordinator.install(in: textView) }
            coordinator.bridge.reload(document.text)
            needsStyle = true
        }
        // O documento mudou por fora (limpar, abrir): o campo refaz o texto. Mudanças do próprio campo já chegaram ao documento.
        if coordinator.bridge.markdown() != document.text {
            coordinator.bridge.reload(document.text)
            needsStyle = true
        }
        if coordinator.fonts != fonts {
            coordinator.fonts = fonts
            (scrollView.documentView as? NSTextView)?.font = fonts.body
            needsStyle = true
        }
        if needsStyle { coordinator.restyle() }
        coordinator.setPreviewing(isPreviewing, in: scrollView)
    }

    /// Leva as mudanças do campo (texto e seleção) para o documento, guarda o desfazer do campo, mantém o cursor fora da linha dos
    /// anexos (`EditorCaret`) e diz às Ferramentas de Escrita quais trechos são anexos.
    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var document: TextEditorDocument
        let bridge: EditorAttachmentBridge
        var fonts = EditorFonts(design: .system, size: .regular)
        /// O desfazer do campo, só dele: recarregar o texto limpa este e nenhum outro.
        private let undo: UndoManager = {
            let manager = UndoManager()
            // Teto de passos: cada um segura imagens coladas e anexos.
            manager.levelsOfUndo = 100
            return manager
        }()

        init(document: TextEditorDocument) {
            self.document = document
            self.bridge = EditorAttachmentBridge { _ in nil }
            super.init()
            bridge.resolve = { [weak self] line in self?.document.content(forLine: line) }
        }

        private var isPreviewing = false

        /// "Formatado": o campo segue montado por baixo da prévia, mas ele ainda seria o primeiro respondedor (Delete, ⌘V e ⌘B mudariam
        /// o texto invisível) e o `accessibilityHidden` do SwiftUI não chega ao AppKit. Sem edição e fora da leitura de tela; ao voltar,
        /// o teclado volta ao campo.
        func setPreviewing(_ value: Bool, in scrollView: NSScrollView) {
            guard value != isPreviewing, let textView = scrollView.documentView as? NSTextView else { return }
            isPreviewing = value
            textView.isEditable = !value
            textView.setAccessibilityHidden(value)
            scrollView.setAccessibilityHidden(value)
            guard !value else { return }
            // Fora da atualização da view: pegar o foco mexe na seleção, e a seleção vai para o documento (estado observado).
            Task { @MainActor in textView.window?.makeFirstResponder(textView) }
        }

        /// Liga o campo à ponte e ao documento atual.
        func install(in textView: EditorTextView) {
            bridge.attach(textView)
            textView.bridge = bridge
            document.attach(bridge)
            textView.onPaste = { [weak self] paste in self?.document.paste(paste) ?? false }
        }

        func undoManager(for view: NSTextView) -> UndoManager? {
            undo
        }

        func textDidChange(_ notification: Notification) {
            sync()
            restyle()
        }

        /// O código em mono e os títulos em negrito, no texto que o campo mostra agora.
        func restyle() {
            guard let textView = bridge.textView else { return }
            MarkdownSourceStyler.apply(fonts, to: textView)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            sync()
        }

        /// Um cursor que cairia colado a um anexo vai para a linha vizinha, no sentido do movimento. O clique vale sempre para depois
        /// do anexo: é onde se espera continuar escrevendo. Seleções de um trecho ficam como estão.
        func textView(
            _ textView: NSTextView, willChangeSelectionFromCharacterRange oldRange: NSRange, toCharacterRange newRange: NSRange
        ) -> NSRange {
            guard newRange.length == 0 else { return newRange }
            let movingForward = NSApp.currentEvent?.type == .leftMouseDown || newRange.location >= oldRange.location
            let location = EditorCaret.location(for: newRange.location, movingForward: movingForward, in: textView.string as NSString)
            return NSRange(location: location, length: 0)
        }

        /// ⌫ e Delete junto de um anexo apagam o bloco, em vez de juntar o texto a ele. Enter num item de lista continua a lista
        /// (num item vazio, sai dela), e Tab e ⇧Tab mudam o nível do item (`MarkdownFormatter`); fora disso, as teclas de sempre.
        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            let markdown = bridge.markdown()
            let selection = bridge.markdownSelection() ?? markdown.utf16.count..<markdown.utf16.count
            let edit: MarkdownEdit?
            switch commandSelector {
            case #selector(NSResponder.deleteBackward(_:)): return bridge.deleteAttachmentBackward()
            case #selector(NSResponder.deleteForward(_:)): return bridge.deleteAttachmentForward()
            case #selector(NSResponder.insertNewline(_:)): edit = MarkdownFormatter.continueBlock(in: markdown, selection: selection)
            case #selector(NSResponder.insertTab(_:)): edit = MarkdownFormatter.indent(in: markdown, selection: selection, outdent: false)
            case #selector(NSResponder.insertBacktab(_:)):
                edit = MarkdownFormatter.indent(in: markdown, selection: selection, outdent: true)
            default: return false
            }
            guard let edit else { return false }
            document.apply(edit)
            textView.scrollRangeToVisible(textView.selectedRange())
            return true
        }

        /// Os anexos ficam fora das reescritas das Ferramentas de Escrita.
        func textView(_ textView: NSTextView, writingToolsIgnoredRangesInEnclosingRange enclosingRange: NSRange) -> [NSValue] {
            bridge.attachmentRanges(in: enclosingRange)
        }

        /// O texto e a seleção saem do mesmo mapa (`EditorAttachmentBridge.currentMapping`), que só é refeito depois de uma edição.
        private func sync() {
            document.sync(markdown: bridge.markdown(), selectionUTF16: bridge.markdownSelection())
        }
    }
}

#if DEBUG
/// Um documento com um cartão e uma imagem, como o editor os mostra.
private struct TextEditorBodySample: View {
    @State private var document: TextEditorDocument = {
        let document = TextEditorDocument()
        document.text = "Visita à obra.\n\n"
        let contact = EmbeddedCard.contact(ContactSnapshot(givenName: "Fulana", familyName: "de Tal", organization: "Empresa"))
        document.insertCards([contact])
        return document
    }()

    var body: some View {
        TextEditorBody(document: document, fonts: EditorFonts(design: .system, size: .regular))
            .frame(width: 520, height: 420)
    }
}

#Preview("Editor de texto") {
    TextEditorBodySample()
}
#endif
