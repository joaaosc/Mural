import MuralKit
import Testing

@testable import Mural

@Suite("Folha do Notas: o que chega")
struct NotesLinkSheetTests {
    private func outcome(_ text: String) -> Result<AppLinkDraft, NotesLinkError> {
        NotesLinkSheet.outcome(for: text) { _ in "Atalhos" }
    }

    @Test("Link do Notas vira rascunho")
    func notesLink() throws {
        let draft = try outcome("applenotes://showNote?identifier=ABC").get()
        #expect(draft.app == .notes)
    }

    @Test("Link de outro app diz de qual é")
    func otherApp() {
        #expect(outcome("shortcuts://open-shortcut?name=Resumo") == .failure(NotesLinkError(message: "Este link é do Atalhos.")))
    }

    @Test("Texto qualquer e endereço web não são de uma nota")
    func anything() {
        let expected = Result<AppLinkDraft, NotesLinkError>.failure(NotesLinkError(message: "Este link não é de uma nota."))
        #expect(outcome("qualquer coisa") == expected)
        #expect(outcome("https://example.com") == expected)
        #expect(outcome("") == expected)
    }
}
