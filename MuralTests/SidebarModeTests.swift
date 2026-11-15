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
                "sidebar-mode-murals", "sidebar-mode-draw", "sidebar-mode-diagrams",
            ])
    }

    @Test("Títulos e textos de busca por modo")
    func titlesAndPrompts() {
        #expect(SidebarMode.allCases.map(\.title) == ["Murais", "Desenhar", "Diagramas"])
        #expect(SidebarMode.murals.searchPrompt == "Buscar nos murais")
        #expect(SidebarMode.draw.searchPrompt.isEmpty)
        #expect(SidebarMode.diagrams.searchPrompt.isEmpty)
    }
}
