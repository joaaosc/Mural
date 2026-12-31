import AppKit
import CoreGraphics
import Testing

@testable import Mural

@Suite("Borda da lista na barra da janela")
@MainActor
struct SidebarEdgeMetricsTests {
    private func width(
        windowMinX: CGFloat = 100, progress: Double, spacerMinX: CGFloat = 80, buttonWidth: CGFloat = 32, gap: CGFloat = 8
    ) -> CGFloat {
        SidebarEdgeMetrics.spacerWidth(
            mainWindowMinX: windowMinX, progress: progress, buttonWidth: buttonWidth, gap: gap, spacerMinX: spacerMinX)
    }

    @Test("Com a lista fechada o espaçador é 0, aberta empurra o botão até a borda, e o meio da animação fica no meio")
    func followsProgress() {
        // 100 + p × 280 − 8 (folga) − 32 (botão) − 8 (vão) − 80 (começo do espaçador)
        #expect(width(progress: 0) == 0)
        #expect(width(progress: 0.5) == CGFloat(112))
        #expect(width(progress: 1) == CGFloat(252))
    }

    @Test("Em tela cheia (janela em x 0, barra em outra janela) a conta usa a tela")
    func fullScreen() {
        #expect(width(windowMinX: 0, progress: 1, spacerMinX: 10) == CGFloat(222))
    }

    @Test("Resultado negativo vira 0")
    func negativeBecomesZero() {
        #expect(width(windowMinX: 0, progress: 0, spacerMinX: 500) == 0)
    }

    @Test("Valores não finitos viram 0")
    func nonFiniteBecomesZero() {
        #expect(width(progress: .nan) == 0)
        #expect(width(progress: .infinity) == 0)
        #expect(width(windowMinX: .infinity, progress: 1) == 0)
        #expect(width(windowMinX: .nan, progress: 1) == 0)
    }

    @Test("A ordem padrão começa pela borda e pelo botão da lista e inclui o painel")
    func defaultOrder() {
        #expect(Array(WindowToolbar.defaultIdentifiers.prefix(2)) == [.sidebarEdge, .sidebar])
        #expect(WindowToolbar.defaultIdentifiers.contains(.panel))
    }

    @Test("O editor é opcional, o favorito segue o tema e a casa vem antes da grade")
    func editorAndHomePlacement() {
        let ids = WindowToolbar.defaultIdentifiers
        #expect(!ids.contains(.textEditor))
        #expect(ids.firstIndex(of: .favorite) == ids.firstIndex(of: .theme)! + 1)
        #expect(ids.firstIndex(of: .galleryGrid) == ids.firstIndex(of: .home)! + 1)
        #expect(WindowToolbar.optionalIdentifiers.contains(.textEditor))
    }

    @Test("A ordem padrão tem sete grupos por função e mantém todos os itens")
    func defaultGroups() {
        let groups = WindowToolbar.defaultIdentifiers.split(separator: .space).map(Array.init)
        #expect(
            groups == [
                [.sidebarEdge, .sidebar],
                [.navigateBack, .navigateForward],
                [.zoom, .minimap, .theme, .favorite],
                [.tabs, .newBoard],
                [.undo, .redo],
                [.info, .export, .help, .iCloudShare],
                [.home, .galleryGrid, .galleryList, .panel, .boardPicker],
            ])
        #expect(!WindowToolbar.defaultIdentifiers.contains(.newBoardFolder))
        #expect(WindowToolbar.optionalIdentifiers.contains(.newBoardFolder))
    }

    @Test("Só o padrão anterior move Novo Mural para depois das abas")
    func newBoardPlacement() throws {
        let current = WindowToolbar.defaultIdentifiers
        let afterTabs = try #require(current.firstIndex(of: .tabs)) + 1
        #expect(current[afterTabs] == .newBoard)
        let previous = current.filter { $0 != .newBoard } + [.newBoard]
        #expect(WindowToolbar.newBoardIndexForPreviousDefault(previous) == afterTabs)
        #expect(WindowToolbar.newBoardIndexForPreviousDefault(previous.filter { $0 != .iCloudShare }) == afterTabs)
        #expect(WindowToolbar.newBoardIndexForPreviousDefault(current) == nil)
        #expect(WindowToolbar.newBoardIndexForPreviousDefault(previous.filter { $0 != .help }) == nil)
    }

    @Test("O minimapa está no padrão, junto do zoom, e não na paleta")
    func minimapIsInTheDefaultSet() {
        let ids = WindowToolbar.defaultIdentifiers
        #expect(ids.firstIndex(of: .minimap) == ids.firstIndex(of: .zoom)! + 1)
        #expect(!WindowToolbar.optionalIdentifiers.contains(.minimap))
        #expect(WindowToolbar.toolbarIdentifier == "mural.window.7")
    }

    @Test("Todo botão da barra, do padrão e da paleta, tem um comando equivalente na barra de menus")
    func everyToolbarItemHasMenuEquivalent() {
        let buttons = Set(WindowToolbar.defaultIdentifiers + WindowToolbar.optionalIdentifiers)
            .subtracting([.sidebarEdge, .space, .flexibleSpace])
        for identifier in buttons {
            #expect(WindowToolbar.menuEquivalents[identifier] != nil, "Sem comando de menu: \(identifier.rawValue)")
        }
        // A tabela não guarda identificador que saiu da barra.
        #expect(Set(WindowToolbar.menuEquivalents.keys).isSubset(of: buttons))
    }

    @Test("Há um vão duplo entre o botão da lista e a navegação de voltar/avançar")
    func gapBetweenSidebarAndNavigation() {
        let ids = WindowToolbar.defaultIdentifiers
        #expect(Array(ids[1...4]) == [.sidebar, .space, .space, .navigateBack])
    }

    @Test("Só a borda e o botão são imóveis, e nada mais entra antes do índice 2")
    func immovableAndInsertion() {
        #expect(WindowToolbar.immovableIdentifiers == [.sidebarEdge, .sidebar])
        #expect(!WindowToolbar.canInsert(.undo, at: 0))
        #expect(!WindowToolbar.canInsert(.undo, at: 1))
        #expect(WindowToolbar.canInsert(.undo, at: 2))
    }
}
