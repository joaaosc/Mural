import MuralKit
import Testing

@testable import MuralEditorKit

@Suite("Textos e atalhos do editor de texto")
struct TextEditorWordingTests {
    @Test("A contagem de palavras usa o singular só para uma")
    func wordCount() {
        #expect(TextEditorWording.wordCount(0) == "0 palavras")
        #expect(TextEditorWording.wordCount(1) == "1 palavra")
        #expect(TextEditorWording.wordCount(12) == "12 palavras")
    }

    @Test("A contagem do rodapé diz palavras e caracteres, no singular só para um")
    func counts() {
        #expect(TextEditorWording.counts(TextCounts(words: 3, characters: 13)) == "3 palavras · 13 caracteres")
        #expect(TextEditorWording.counts(TextCounts(words: 1, characters: 1)) == "1 palavra · 1 caractere")
    }

    @Test("O menu Editar oferece as transformações menos \"como está\" e as listas (que são do menu Formatar), e só duas têm atalho")
    func formatsAndShortcuts() {
        let formats = TextEditorWording.formats
        #expect(formats == [.tidy, .joinedLines, .lowercase, .uppercase])
        let shortcuts = formats.compactMap(TextEditorWording.shortcut(for:))
        #expect(shortcuts == ["k", "u"])
        #expect(TextEditorWording.shortcut(for: .bulletList) == nil && TextEditorWording.shortcut(for: .tidy) == nil)
    }
}
