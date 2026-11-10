import MuralKit

/// Os textos do editor de texto que dependem de números e de formatações. Funções puras, para testar sem tela.
public nonisolated enum TextEditorWording {
    /// "1 palavra", "12 palavras", "0 palavras".
    public static func wordCount(_ count: Int) -> String {
        count == 1 ? "1 palavra" : "\(count) palavras"
    }

    /// "12 palavras · 64 caracteres", a contagem do rodapé do editor.
    public static func counts(_ counts: TextCounts) -> String {
        let characters = counts.characters == 1 ? "1 caractere" : "\(counts.characters) caracteres"
        return "\(wordCount(counts.words)) · \(characters)"
    }

    /// As transformações do texto que o editor oferece (menu Editar e "Transformar texto" na barra): todas as de `PasteTextFormat`,
    /// menos "como está" e as listas, que no editor são estilos do Markdown e alternam (`MarkdownCommand.list`).
    public static var formats: [PasteTextFormat] {
        PasteTextFormat.allCases.filter { ![.original, .bulletList, .taskList].contains($0) }
    }

    /// O atalho de menu da transformação, quando tem: ⌘⇧U maiúsculas, ⌘⇧K minúsculas.
    public static func shortcut(for format: PasteTextFormat) -> Character? {
        switch format {
        case .uppercase: "u"
        case .lowercase: "k"
        case .original, .tidy, .joinedLines, .bulletList, .taskList: nil
        }
    }
}
