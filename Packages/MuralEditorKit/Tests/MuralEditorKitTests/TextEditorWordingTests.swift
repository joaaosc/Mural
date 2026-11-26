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

    @Test("O aviso e a pergunta do rascunho: nenhum quando tudo foi guardado, singular e plural, e a gravação que falhou")
    func draftWarningAndCloseQuestion() {
        #expect(TextEditorWording.draftWarning(.saved) == nil)
        #expect(TextEditorWording.closeQuestion(for: .saved) == nil)

        #expect(
            TextEditorWording.draftWarning(.imagesLeftOut(1))
                == "1 imagem ficou fora do rascunho guardado. Tire imagens do texto para guardar tudo.")
        #expect(
            TextEditorWording.draftWarning(.imagesLeftOut(3))
                == "3 imagens ficaram fora do rascunho guardado. Tire imagens do texto para guardar tudo.")
        #expect(
            TextEditorWording.draftWarning(.notSaved)
                == "As últimas mudanças não foram guardadas no rascunho. Encurte o texto ou libere espaço no disco.")

        let limits = "O rascunho guarda até 50 imagens e 128 MB. Ao abrir de novo, o texto volta sem "
        let one = TextEditorWording.closeQuestion(for: .imagesLeftOut(1))
        #expect(
            one
                == TextEditorCloseQuestion(
                    title: "Fechar sem 1 imagem?", message: limits + "ela.", confirmTitle: "Fechar sem a imagem", discardsText: false))
        let many = TextEditorWording.closeQuestion(for: .imagesLeftOut(2))
        #expect(
            many
                == TextEditorCloseQuestion(
                    title: "Fechar sem 2 imagens?", message: limits + "elas.", confirmTitle: "Fechar sem as imagens",
                    discardsText: false))
        #expect(
            TextEditorWording.closeQuestion(for: .notSaved)
                == TextEditorCloseQuestion(
                    title: "Fechar sem guardar as últimas mudanças?",
                    message: "O rascunho não pôde ser gravado. Ao abrir de novo, volta a versão guardada antes.",
                    confirmTitle: "Fechar sem guardar", discardsText: false))
    }
}
