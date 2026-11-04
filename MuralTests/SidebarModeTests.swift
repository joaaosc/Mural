import Testing

@testable import Mural

@Suite("Modos da barra lateral")
@MainActor
struct SidebarModeTests {
    @Test("São três, com identificadores estáveis")
    func identifiers() {
        #expect(SidebarMode.allCases.count == 3)
        #expect(
            SidebarMode.allCases.map(\.accessibilityIdentifier) == [
                "sidebar-mode-murals", "sidebar-mode-search", "sidebar-mode-draw",
            ])
    }

    @Test("Títulos e textos de busca por modo")
    func titlesAndPrompts() {
        #expect(SidebarMode.allCases.map(\.title) == ["Murais", "Buscar", "Desenhar"])
        #expect(SidebarMode.murals.searchPrompt == "Buscar mural")
        #expect(SidebarMode.search.searchPrompt == "Buscar em todos os murais")
        #expect(SidebarMode.draw.searchPrompt.isEmpty)
    }
}
