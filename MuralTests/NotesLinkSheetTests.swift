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

    @Test("O nome do app vem do fecho com o app certo")
    func appNameArgument() {
        var received: AppLinkApp?
        _ = NotesLinkSheet.outcome(for: "shortcuts://open-shortcut?name=Resumo") {
            received = $0
            return "X"
        }
        #expect(received == .shortcuts)
    }

    @Test("Várias URLs: as válidas passam, as outras são contadas e a primeira recusa é guardada")
    func batch() {
        let result = NotesLinkSheet.batch(
            for: [
                "applenotes://showNote?identifier=A", "https://example.com", "applenotes://showNote?identifier=B",
                "shortcuts://open-shortcut?name=Resumo",
            ]
        ) { _ in "Atalhos" }
        #expect(result.drafts.count == 2)
        #expect(result.ignored == 2)
        #expect(result.firstFailure == NotesLinkError(message: "Este link não é de uma nota."))
        let none = NotesLinkSheet.batch(for: ["https://example.com"]) { _ in "Atalhos" }
        #expect(none.drafts.isEmpty && none.ignored == 1)
    }

    @Test("Texto qualquer e endereço web não são de uma nota")
    func anything() {
        let expected = Result<AppLinkDraft, NotesLinkError>.failure(NotesLinkError(message: "Este link não é de uma nota."))
        #expect(outcome("qualquer coisa") == expected)
        #expect(outcome("https://example.com") == expected)
        #expect(outcome("") == expected)
    }
}
