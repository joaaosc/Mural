import Testing

@testable import Mural

@Suite("Modos da barra lateral")
@MainActor
struct SidebarModeTests {
    @Test("São dois, com identificadores estáveis")
    func identifiers() {
        #expect(SidebarMode.allCases.count == 2)
        #expect(
            SidebarMode.allCases.map(\.accessibilityIdentifier) == [
                "sidebar-mode-murals", "sidebar-mode-draw",
            ])
    }

    @Test("Títulos e textos de busca por modo")
    func titlesAndPrompts() {
        #expect(SidebarMode.allCases.map(\.title) == ["Murais", "Desenhar"])
        #expect(SidebarMode.murals.searchPrompt == "Buscar nos murais")
        #expect(SidebarMode.draw.searchPrompt.isEmpty)
    }
}
