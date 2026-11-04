import MuralSearch
import Testing

@testable import Mural

@Suite("Sugestões do editor de etiquetas")
@MainActor
struct TagEditorSheetTests {
    private let catalog = [
        TagSummary(name: "Viagem", count: 3),
        TagSummary(name: "Trabalho", count: 9),
        TagSummary(name: "Tarefa", count: 5),
        TagSummary(name: "Ação", count: 1),
    ]

    @Test("Prefixo ignora maiúsculas e acentos")
    func prefixIgnoresCaseAndAccents() {
        #expect(TagEditorSheet.suggestions(for: "tra", in: catalog, excluding: []) == ["Trabalho"])
        #expect(TagEditorSheet.suggestions(for: "ACA", in: catalog, excluding: []) == ["Ação"])
    }

    @Test("Exclui as etiquetas já presentes")
    func excludesPresent() {
        #expect(TagEditorSheet.suggestions(for: "t", in: catalog, excluding: ["trabalho"]) == ["Tarefa"])
    }

    @Test("Campo vazio devolve as mais usadas")
    func emptyDraftReturnsMostUsed() {
        #expect(TagEditorSheet.suggestions(for: "", in: catalog, excluding: []) == ["Trabalho", "Tarefa", "Viagem", "Ação"])
    }

    @Test("Respeita o limite")
    func respectsLimit() {
        #expect(TagEditorSheet.suggestions(for: "", in: catalog, excluding: [], limit: 2) == ["Trabalho", "Tarefa"])
    }

    @Test("Só espaços conta como vazio")
    func whitespaceCountsAsEmpty() {
        #expect(
            TagEditorSheet.suggestions(for: "   ", in: catalog, excluding: [], limit: 1) == ["Trabalho"])
    }
}
