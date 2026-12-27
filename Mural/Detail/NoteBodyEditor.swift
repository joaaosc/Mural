import AppKit
import MuralEditorKit
import MuralKit
import SwiftUI

/// Liga o texto do corpo da nota (AppKit) ao restante do editor: foco, as formatações do menu Formatar
/// (`MarkdownFormatter`, as mesmas do editor de texto), Enter e Tab nas listas e inserção de imagens,
/// tudo pelo caminho de edição do `NSTextView` para que o ⌘Z desfaça, um passo por ação.
@MainActor @Observable
final class NoteBodyEditorController {
    /// Verdadeiro enquanto o texto do corpo é o primeiro respondedor.
    private(set) var isFirstResponder = false

    @ObservationIgnored private(set) weak var textView: NSTextView?
    @ObservationIgnored private var focusRequest: FocusRequest?

    private struct FocusRequest {
        let atEnd: Bool
    }

    /// Chamado pelo editor ao montar o `NSTextView`.
    func attach(_ textView: NSTextView) {
        self.textView = textView
        performPendingFocus()
    }

    func setFirstResponder(_ value: Bool) {
        if isFirstResponder != value { isFirstResponder = value }
    }

    /// Faz o texto virar primeiro respondedor; se ainda não está numa janela, faz quando entrar.
    func focus(atEnd: Bool = false) {
        focusRequest = FocusRequest(atEnd: atEnd)
        performPendingFocus()
    }

    /// Tenta atender o pedido de foco guardado; chamado também quando o texto entra numa janela.
    func performPendingFocus() {
        guard let request = focusRequest, let textView, let window = textView.window else { return }
        focusRequest = nil
        if request.atEnd { textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0)) }
        window.makeFirstResponder(textView)
    }

    // MARK: Edição

    /// Uma formatação do Markdown na seleção, sobre o texto atual; um ⌘Z desfaz.
    func perform(_ command: MarkdownCommand) {
        guard let textView else { return }
        guard let selection = selection(of: textView) else { return }
        commit(MarkdownFormatter.apply(command, to: textView.string, selection: selection), in: textView)
    }

    /// Há texto de uma linha só selecionado, que o link envolve.
    var wrapsSelectionInLink: Bool {
        guard let textView else { return false }
        guard let selection = selection(of: textView) else { return false }
        return MarkdownFormatter.wrapsSelectionInLink(textView.string, selection: selection)
    }

    /// Enter num item de lista continua a lista (num item vazio, sai dela); Tab e ⇧Tab mudam o nível do item.
    /// - Returns: `false` fora desses casos, e a tecla fica com o campo.
    func handle(_ command: Selector, in textView: NSTextView) -> Bool {
        let text = textView.string
        guard let selection = selection(of: textView) else { return false }
        let edit: MarkdownEdit?
        switch command {
        case #selector(NSResponder.insertNewline(_:)): edit = MarkdownFormatter.continueBlock(in: text, selection: selection)
        case #selector(NSResponder.insertTab(_:)): edit = MarkdownFormatter.indent(in: text, selection: selection, outdent: false)
        case #selector(NSResponder.insertBacktab(_:)): edit = MarkdownFormatter.indent(in: text, selection: selection, outdent: true)
        default: return false
        }
        guard let edit else { return false }
        commit(edit, in: textView)
        return true
    }

    private func selection(of textView: NSTextView) -> Range<Int>? {
        let range = textView.selectedRange()
        let length = (textView.string as NSString).length
        guard range.location != NSNotFound, range.location <= length, range.length <= length - range.location else { return nil }
        return range.location..<(range.location + range.length)
    }

    private func commit(_ edit: MarkdownEdit?, in textView: NSTextView) {
        guard let edit else { return }
        if edit.text != textView.string, !replaceString(with: edit.text, in: textView) { return }
        let length = (textView.string as NSString).length
        let location = min(edit.selection.lowerBound, length)
        let selection = NSRange(location: location, length: min(edit.selection.count, length - location))
        textView.setSelectedRange(selection)
        textView.scrollRangeToVisible(textView.selectedRange())
    }

    /// Insere as peças no cursor (no lugar da seleção): texto como veio e uma linha provisória por
    /// imagem, cada uma num bloco próprio.
    /// - Returns: o marcador de cada imagem, na ordem, com a fonte a gravar.
    func insert(_ pieces: [NoteImagePaste.Piece]) -> [(token: UUID, source: NoteImagePaste.Source)] {
        guard let textView else { return [] }
        let selected = textView.selectedRange()
        let text = textView.string as NSString
        guard selected.location != NSNotFound, selected.location <= text.length,
            selected.length <= text.length - selected.location
        else { return [] }
        let before = text.substring(to: selected.location)
        let after = text.substring(from: selected.location + selected.length)

        var built = ""
        var tokens: [(token: UUID, source: NoteImagePaste.Source)] = []
        var lastWasImage = false
        for piece in pieces {
            switch piece {
            case .text(let chunk):
                if lastWasImage {
                    built += "\n\n" + chunk.drop { $0 == "\n" }
                } else {
                    built += chunk
                }
                lastWasImage = false
            case .image(let source):
                let token = UUID()
                let preceding = before + built
                built += NoteImageMarkup.insertion(
                    of: [NoteImageMarkup.pendingLine(token: token)], after: preceding[...], before: "")
                tokens.append((token, source))
                lastWasImage = true
            }
        }
        if lastWasImage {
            let leading = after.prefix { $0 == "\n" }.count
            if !after.allSatisfy(\.isWhitespace) { built += String(repeating: "\n", count: max(0, 2 - leading)) }
        }

        let attributed = NSAttributedString(string: built, attributes: textView.typingAttributes)
        guard textView.shouldChangeText(in: selected, replacementString: built), let storage = textView.textStorage else { return [] }
        storage.replaceCharacters(in: selected, with: attributed)
        textView.didChangeText()
        let location = min(selected.location + (built as NSString).length, storage.length)
        textView.setSelectedRange(NSRange(location: location, length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
        return tokens
    }

    /// O mesmo que `insert`, mas no fim do texto.
    func appendAtEnd(_ pieces: [NoteImagePaste.Piece]) -> [(token: UUID, source: NoteImagePaste.Source)] {
        guard let textView else { return [] }
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        return insert(pieces)
    }

    /// Troca a linha do marcador no texto vivo, desfazível.
    /// - Returns: `false` se o marcador não está mais no texto.
    func replacePending(_ token: UUID, with markdown: String) -> Bool {
        (textView as? MarkdownSourceTextView)?.settledTokens.insert(token)
        guard let textView,
            let newText = NoteImageMarkup.replacingPending(token, with: markdown, in: textView.string)
        else { return false }
        return replaceString(with: newText, in: textView)
    }

    /// Troca só o trecho que mudou (entre o prefixo e o sufixo comuns), pelo caminho que registra o desfazer.
    @discardableResult
    private func replaceString(with newText: String, in textView: NSTextView) -> Bool {
        let old = Array(textView.string.utf16)
        let new = Array(newText.utf16)
        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
            old[old.count - 1 - suffix] == new[new.count - 1 - suffix]
        {
            suffix += 1
        }
        let range = NSRange(location: prefix, length: old.count - prefix - suffix)
        let replacement = String(decoding: new[prefix..<(new.count - suffix)], as: UTF16.self)
        // Um passo próprio do ⌘Z: sem isto, a formatação logo depois de digitar sairia junto com a digitação.
        textView.breakUndoCoalescing()
        guard textView.shouldChangeText(in: range, replacementString: replacement), let storage = textView.textStorage else { return false }
        let attributed = NSAttributedString(string: replacement, attributes: textView.typingAttributes)
        storage.replaceCharacters(in: range, with: attributed)
        textView.didChangeText()
        return true
    }
}

/// `NSTextView` do corpo: aceita imagens ao colar e ao soltar, e conclui a edição com Esc.
class MarkdownSourceTextView: NSTextView {
    /// Chamado com as peças quando o colar ou soltar traz alguma imagem.
    var onPasteImages: (([NoteImagePaste.Piece]) -> Void)?
    var onEscape: (() -> Void)?
    var onFirstResponderChange: ((Bool) -> Void)?
    var onWindowChange: (() -> Void)?
    /// Marcadores de imagem já atendidos: ninguém mais troca a linha provisória deles.
    var settledTokens: Set<UUID> = []

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        var types = super.readablePasteboardTypes
        let extra: [NSPasteboard.PasteboardType] = [
            .fileURL, .png, .tiff, .rtfd, .init("com.apple.webarchive"), .init("public.jpeg"),
            .init("public.heic"), .init("com.compuserve.gif"),
        ]
        types += extra.filter { !types.contains($0) }
        return types
    }

    override func readSelection(from pboard: NSPasteboard) -> Bool {
        if pasteTable(from: pboard) || pasteImages(from: pboard) { return true }
        return super.readSelection(from: pboard)
    }

    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if pasteTable(from: pboard) || pasteImages(from: pboard) { return true }
        return super.readSelection(from: pboard, type: type)
    }

    /// Células do Excel ou do Numbers viram tabela em Markdown, num bloco próprio. Antes das imagens: o Excel copia as células também
    /// como imagem delas.
    private func pasteTable(from pasteboard: NSPasteboard) -> Bool {
        guard isEditable, let text = pasteboard.string(forType: .string), let table = TableText.markdown(ofPasted: text) else {
            return false
        }
        let range = selectedRange()
        let whole = string as NSString
        let block = NoteImageMarkup.insertion(
            of: [table], after: whole.substring(to: range.location)[...], before: whole.substring(from: NSMaxRange(range))[...])
        insertText(block, replacementRange: range)
        return true
    }

    private func pasteImages(from pasteboard: NSPasteboard) -> Bool {
        guard let onPasteImages, let pieces = NoteImagePaste.read(from: pasteboard) else { return false }
        onPasteImages(pieces)
        return true
    }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func becomeFirstResponder() -> Bool {
        let result = super.becomeFirstResponder()
        if result { onFirstResponderChange?(true) }
        return result
    }

    override func resignFirstResponder() -> Bool {
        let result = super.resignFirstResponder()
        if result { onFirstResponderChange?(false) }
        return result
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            center.removeObserver(self, name: name, object: nil)
            if window != nil { center.addObserver(self, selector: #selector(skipSettledPending), name: name, object: nil) }
        }
        if window != nil { onWindowChange?() }
    }

    /// Colar uma imagem são dois passos no desfazer: a linha provisória e a troca dela pela imagem. Para a pessoa é um só: o ⌘Z (ou o
    /// ⇧⌘Z) que para numa linha provisória já atendida segue até o passo seguinte. Refazer uma imagem desfeita antes de chegar volta.
    /// shortcut: o que foi digitado enquanto a imagem chegava é desfeito junto; separar se a espera um dia passar de um instante.
    @objc private func skipSettledPending(_ notification: Notification) {
        guard let undoManager, notification.object as? UndoManager === undoManager,
            settledTokens.contains(where: { string.contains(NoteImageMarkup.pendingLine(token: $0)) })
        else { return }
        if notification.name == .NSUndoManagerDidRedoChange, undoManager.canRedo {
            undoManager.redo()
        } else if undoManager.canUndo {
            undoManager.undo()
        }
    }
}

/// Corpo da nota em Markdown: texto puro, na fonte escolhida para o editor (`EditorFonts`, com o código em mono e
/// os títulos em negrito), com ⌘V, Editar › Colar, soltar de imagens e a barra de busca do sistema (⌘F).
struct NoteBodyEditor: NSViewRepresentable {
    @Binding var text: String
    let controller: NoteBodyEditorController
    let fonts: EditorFonts
    let onImages: ([(token: UUID, source: NoteImagePaste.Source)]) -> Void
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        let textView = MarkdownSourceTextView(usingTextLayoutManager: true)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainerInset = NSSize(width: 0, height: 4)

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.setAccessibilityLabel(String(localized: "Texto da nota em Markdown", comment: "Rótulo falado do campo de edição da nota"))

        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        textView.font = fonts.body
        textView.textColor = .labelColor
        textView.defaultParagraphStyle = style
        textView.typingAttributes = [.font: fonts.body, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
        textView.string = text
        MarkdownSourceStyler.apply(fonts, to: textView)
        context.coordinator.appliedFonts = fonts

        textView.delegate = context.coordinator
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.hasHorizontalScroller = false
        configure(textView, controller: controller)
        controller.attach(textView)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        sync(scrollView, coordinator: context.coordinator)
    }

    /// O corpo de `updateNSView`, separado para o teste exercitar o caminho real (um `Context` não se cria à mão).
    func sync(_ scrollView: NSScrollView, coordinator: Coordinator) {
        guard let textView = scrollView.documentView as? MarkdownSourceTextView else { return }
        configure(textView, controller: controller)
        // Só quando algo veio de fora (outra fonte, texto trocado): o que se digita já é estilizado em `textDidChange`.
        var needsStyle = false
        // Com composição de método de entrada ou Ferramentas de Escrita ativas o estilizador sai sem fazer nada: a fonte só conta
        // como aplicada quando ele rodou de verdade, senão o zoom se perderia até a próxima mudança de fonte.
        let canStyle = !textView.hasMarkedText() && !textView.isWritingToolsActive
        let fontsChanged = coordinator.appliedFonts != fonts && canStyle
        let anchor = fontsChanged ? ReadingAnchor(textView) : nil
        // A fonte nova chega pelo estilizador, que já põe uma fonte em cada trecho do texto e a de digitar: pôr antes a fonte base
        // (`textView.font`) reescreveria o documento inteiro uma vez a mais a cada passo do zoom.
        if fontsChanged {
            coordinator.appliedFonts = fonts
            needsStyle = true
        }
        if textView.string != text {
            let selection = textView.selectedRange()
            textView.string = text
            let length = (text as NSString).length
            let location = min(selection.location, length)
            textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
            needsStyle = true
        }
        if needsStyle { MarkdownSourceStyler.apply(fonts, to: textView) }
        // O refluxo da letra nova muda a altura de tudo: devolve a posição de leitura (o cursor, ou o trecho do alto).
        anchor?.restore()
    }

    private func configure(_ textView: MarkdownSourceTextView, controller: NoteBodyEditorController) {
        textView.onEscape = onEscape
        textView.onPasteImages = { [controller, onImages] pieces in
            onImages(controller.insert(pieces))
        }
        textView.onFirstResponderChange = { [controller] value in controller.setFirstResponder(value) }
        textView.onWindowChange = { [controller] in controller.performPendingFocus() }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteBodyEditor
        /// A fonte já posta no campo, para trocar só quando a escolha muda.
        var appliedFonts: EditorFonts?

        init(_ parent: NoteBodyEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            if parent.text != textView.string { parent.text = textView.string }
            MarkdownSourceStyler.apply(parent.fonts, to: textView)
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            parent.controller.handle(commandSelector, in: textView)
        }
    }
}

/// A posição de leitura antes de trocar a fonte: com o campo em edição, a linha do cursor; sem edição, o primeiro trecho visível
/// do alto, que volta para o alto depois do refluxo.
@MainActor
private struct ReadingAnchor {
    let textView: NSTextView
    let editing: Bool
    let topCharacter: Int

    init(_ textView: NSTextView) {
        self.textView = textView
        editing = textView.window?.firstResponder === textView
        topCharacter = textView.characterIndexForInsertion(at: textView.visibleRect.origin)
    }

    func restore() {
        if editing {
            textView.scrollRangeToVisible(textView.selectedRange())
            return
        }
        guard let layout = textView.textLayoutManager, let content = layout.textContentManager,
            let location = content.location(content.documentRange.location, offsetBy: topCharacter),
            let upToAnchor = NSTextRange(location: content.documentRange.location, end: location)
        else { return }
        // Só do começo até o trecho do alto: a altura dele depende só do que vem antes, e diagramar o resto de uma nota longa a
        // cada passo do zoom era o custo.
        layout.ensureLayout(for: upToAnchor)
        guard let fragment = layout.textLayoutFragment(for: location), let clip = textView.enclosingScrollView?.contentView
        else { return }
        clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: fragment.layoutFragmentFrame.minY + textView.textContainerOrigin.y))
        textView.enclosingScrollView?.reflectScrolledClipView(clip)
    }
}
