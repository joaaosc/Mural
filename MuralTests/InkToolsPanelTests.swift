import Foundation
import MuralKit
import Testing

@testable import Mural

/// O painel de desenho da barra lateral: quando aparece e o que cada item do seletor de ferramenta representa.
@Suite("Painel de desenho")
@MainActor
struct InkToolsPanelTests {
    private let tall = InkToolsPanelVisibility.Room(sidebarHeight: InkToolsPanelVisibility.minimumSidebarHeight + 200)

    @Test("Aparece com um mural aberto, sem a galeria na frente e com a barra alta o bastante")
    func showsWithAnOpenBoard() {
        #expect(InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, room: tall, isCollapsed: false))
        #expect(InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, room: tall, isCollapsed: true))
    }

    @Test("Some sem aba, com a galeria na frente, com a barra baixa e antes da primeira medida")
    func hidesWithoutTabWithGalleryAndInShortSidebar() {
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: false, showsGallery: false, room: tall, isCollapsed: false))
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: true, room: tall, isCollapsed: false))
        let short = InkToolsPanelVisibility.Room(sidebarHeight: 200)
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, room: short, isCollapsed: false))
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, room: short, isCollapsed: true))
        // Sem medida ainda, o painel espera.
        #expect(!InkToolsPanelVisibility.shows(hasSelectedTab: true, showsGallery: false, room: nil, isCollapsed: false))
    }

    @Test("Recolhido, o painel cabe numa barra mais baixa que aberto; cada limiar é inclusivo")
    func collapsedPanelNeedsLessRoom() {
        let open = InkToolsPanelVisibility.minimumSidebarHeight
        let collapsed = InkToolsPanelVisibility.minimumCollapsedSidebarHeight
        #expect(collapsed < open)
        let between = InkToolsPanelVisibility.Room(sidebarHeight: (open + collapsed) / 2)
        #expect(between.fits(isCollapsed: true) && !between.fits(isCollapsed: false), "entre os dois, só o recolhido aparece")
        #expect(InkToolsPanelVisibility.Room(sidebarHeight: open).fitsOpen)
        #expect(!InkToolsPanelVisibility.Room(sidebarHeight: open - 1).fitsOpen)
        #expect(InkToolsPanelVisibility.Room(sidebarHeight: collapsed).fitsCollapsed)
        #expect(!InkToolsPanelVisibility.Room(sidebarHeight: collapsed - 1).fitsCollapsed)
    }

    @Test("A medida só muda ao cruzar um limiar: redimensionar a janela dentro da mesma faixa não refaz a barra")
    func roomChangesOnlyAcrossThresholds() {
        let open = InkToolsPanelVisibility.minimumSidebarHeight
        #expect(InkToolsPanelVisibility.Room(sidebarHeight: open + 10) == InkToolsPanelVisibility.Room(sidebarHeight: open + 300))
        #expect(InkToolsPanelVisibility.Room(sidebarHeight: open - 10) != InkToolsPanelVisibility.Room(sidebarHeight: open + 10))
    }

    @Test("O seletor mostra o modo da caixa de ferramentas")
    func toolFollowsTheToolboxMode() {
        #expect(InkPanelTool(mode: nil) == .noTool)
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
        #expect(InkPanelTool.noTool.help == "Nenhuma Ferramenta (Esc)")
        #expect(InkPanelTool.eraser.title == InkWording.eraser && InkPanelTool.noTool.title == InkWording.noTool)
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
