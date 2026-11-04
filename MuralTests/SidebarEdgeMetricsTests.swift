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
        // 100 + p × 241 − 8 (folga) − 32 (botão) − 8 (vão) − 80 (começo do espaçador)
        #expect(width(progress: 0) == 0)
        #expect(width(progress: 0.5) == CGFloat(92.5))
        #expect(width(progress: 1) == CGFloat(213))
    }

    @Test("Em tela cheia (janela em x 0, barra em outra janela) a conta usa a tela")
    func fullScreen() {
        #expect(width(windowMinX: 0, progress: 1, spacerMinX: 10) == CGFloat(183))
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

    @Test("O editor de texto fica entre o tema e o favorito, a casa antes da grade, e nenhum dos dois está na paleta")
    func editorAndHomePlacement() {
        let ids = WindowToolbar.defaultIdentifiers
        #expect(ids.firstIndex(of: .textEditor) == ids.firstIndex(of: .theme)! + 1)
        #expect(ids.firstIndex(of: .favorite) == ids.firstIndex(of: .textEditor)! + 1)
        #expect(ids.firstIndex(of: .galleryGrid) == ids.firstIndex(of: .home)! + 1)
        #expect(!WindowToolbar.optionalIdentifiers.contains(.textEditor))
    }

    @Test("Há um vão duplo entre o botão da lista e a cápsula de desfazer")
    func gapBetweenSidebarAndUndo() {
        let ids = WindowToolbar.defaultIdentifiers
        #expect(Array(ids[1...4]) == [.sidebar, .space, .space, .undo])
    }

    @Test("Só a borda e o botão são imóveis, e nada mais entra antes do índice 2")
    func immovableAndInsertion() {
        #expect(WindowToolbar.immovableIdentifiers == [.sidebarEdge, .sidebar])
        #expect(!WindowToolbar.canInsert(.undo, at: 0))
        #expect(!WindowToolbar.canInsert(.undo, at: 1))
        #expect(WindowToolbar.canInsert(.undo, at: 2))
    }
}
