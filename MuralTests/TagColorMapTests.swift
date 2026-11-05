import MuralKit
import Testing

@testable import Mural

/// O mapa nome → cor das cápsulas de etiqueta e o texto falado delas.
@Suite("Cores das etiquetas")
@MainActor
struct TagColorMapTests {
    @Test("Etiqueta sem cor definida não tem cor (cápsula neutra)")
    func missingColorIsNil() {
        let map = TagColorMap([TagColorAssignment(name: "Viagem", color: .green)])
        #expect(map.color(for: "Outra") == nil)
        #expect(TagColorMap.empty.color(for: "Viagem") == nil)
    }

    @Test("O nome é comparado por TagName.key: maiúsculas e acentos não importam")
    func lookupUsesNormalizedKey() {
        let map = TagColorMap([TagColorAssignment(name: "Viagem", color: .green)])
        #expect(map.color(for: "viagem") == .green)
        #expect(map.color(for: "VIÁGEM") == .green)
    }

    @Test("Duas atribuições para o mesmo nome: vale a primeira")
    func firstAssignmentWins() {
        let map = TagColorMap([
            TagColorAssignment(name: "Praia", color: .blue), TagColorAssignment(name: "praia", color: .red),
        ])
        #expect(map.color(for: "Praia") == .blue)
    }

    @Test("O texto das etiquetas é o mesmo no valor do cartão e no rótulo da fileira")
    func tagsTextMatchesCardValue() {
        var item = BoardItem(kind: .text, title: "Nota")
        item.tags = ["a", "b"]
        #expect(CardAccessibilityValue.tagsText(item.tags) == "Etiquetas: a, b")
        #expect(CardAccessibilityValue.text(for: item) == CardAccessibilityValue.tagsText(item.tags))
    }
}
