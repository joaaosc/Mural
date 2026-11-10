import AppKit

/// Mostra o Markdown de um campo de texto com a fonte escolhida (`EditorFonts`), o código em mono e os títulos em negrito.
///
/// Só mexe no atributo de fonte, e só onde ele difere do que já está: o texto, a seleção e o desfazer ficam como estão (mudar
/// atributo direto no armazenamento não registra desfazer), e um texto longo não é redesenhado inteiro a cada tecla. Fica parado
/// enquanto há composição de um método de entrada ou as Ferramentas de Escrita reescrevem o texto: a próxima mudança acerta.
public enum MarkdownSourceStyler {
    public static func apply(_ fonts: EditorFonts, to textView: NSTextView) {
        textView.typingAttributes[.font] = fonts.body
        guard let storage = textView.textStorage, storage.length > 0, !textView.hasMarkedText(), !textView.isWritingToolsActive
        else { return }
        let runs = MarkdownFormatter.styleRuns(in: storage.string)
        storage.beginEditing()
        var position = 0
        for run in runs where run.range.upperBound <= storage.length {
            if run.range.lowerBound > position { set(fonts.body, in: position..<run.range.lowerBound, of: storage) }
            set(run.style == .code ? fonts.code : fonts.heading, in: run.range, of: storage)
            position = run.range.upperBound
        }
        if position < storage.length { set(fonts.body, in: position..<storage.length, of: storage) }
        storage.endEditing()
    }

    private static func set(_ font: NSFont, in range: Range<Int>, of storage: NSTextStorage) {
        storage.enumerateAttribute(.font, in: NSRange(location: range.lowerBound, length: range.count)) { value, subrange, _ in
            if (value as? NSFont) != font { storage.addAttribute(.font, value: font, range: subrange) }
        }
    }
}
