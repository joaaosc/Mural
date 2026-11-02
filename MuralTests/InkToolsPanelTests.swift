import Foundation
import MuralKit
import Testing

@testable import Mural

/// O painel de desenho da barra lateral: quando aparece e o que cada item do seletor de ferramenta representa.
@Suite("Painel de desenho")
@MainActor
struct InkToolsPanelTests {
    private let tall = InkToolsPanelVisibility.minimumSidebarHeight + 200

    @Test("Aparece com um mural aberto, sem a galeria na frente e com a barra alta o bastante")
    func showsWithAnOpenBoard() {
        #expect(InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, sidebarHeight: tall))
    }

    @Test("Some sem aba, com a galeria na frente e com a barra baixa")
    func hidesWithoutTabWithGalleryAndInShortSidebar() {
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: false, showsGallery: false, sidebarHeight: tall))
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: true, sidebarHeight: tall))
        let short = InkToolsPanelVisibility.minimumSidebarHeight - 1
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, sidebarHeight: short))
        // Sem medida ainda, o painel espera.
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, sidebarHeight: 0))
    }

    @Test("O limiar é inclusivo e deixa lugar para a lista de murais")
    func thresholdIsInclusive() {
        let minimum = InkToolsPanelVisibility.minimumSidebarHeight
        #expect(InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, sidebarHeight: minimum))
        #expect(minimum >= 500, "abaixo disso o painel tomaria quase toda a barra")
    }

    @Test("O seletor mostra o modo da caixa de ferramentas")
    func toolFollowsTheToolboxMode() {
        #expect(InkPanelTool(mode: nil) == .none)
        #expect(InkPanelTool(mode: .erase) == .eraser)
        #expect(InkPanelTool(mode: .draw(.pen)) == .pen)
        #expect(InkPanelTool(mode: .draw(.marker)) == .marker)
        #expect(InkPanelTool(mode: .draw(.highlighter)) == .highlighter)
        #expect(InkPanelTool.allCases.compactMap(\.inkTool) == InkTool.allCases)
    }

    @Test("Cada ferramenta tem nome, a tecla do menu na dica, símbolo e identificador próprios")
    func toolsCarryTheMenuWording() {
        #expect(InkPanelTool.pen.help == "Lápis (P)")
        #expect(InkPanelTool.marker.help == "Marcador (M)")
        #expect(InkPanelTool.highlighter.help == "Marca-texto (H)")
        #expect(InkPanelTool.eraser.help == "Apagador (E)")
        #expect(InkPanelTool.none.help == "Nenhuma Ferramenta (Esc)")
        #expect(Set(InkPanelTool.allCases.map(\.systemImage)).count == InkPanelTool.allCases.count)
        #expect(
            InkPanelTool.allCases.map(\.accessibilityIdentifier) == [
                "ink-tool-none", "ink-tool-pen", "ink-tool-marker", "ink-tool-highlighter", "ink-tool-eraser",
            ])
    }

    @Test("O identificador da bolinha é o código da cor sem # e sem a opacidade, em minúsculas")
    func colorIdentifier() {
        #expect(InkColor(red: 0x00, green: 0x7A, blue: 0xFF).panelIdentifier == "ink-color-007aff")
        #expect(InkColor.black.panelIdentifier == "ink-color-000000")
        let identifiers = InkPalette.swatches.map(\.color.panelIdentifier)
        #expect(Set(identifiers).count == InkPalette.swatches.count, "as 12 cores fixas têm identificadores distintos")
    }
}
