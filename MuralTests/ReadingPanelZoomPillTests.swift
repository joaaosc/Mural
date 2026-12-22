import CoreGraphics
import Testing

@testable import Mural

@MainActor
struct ReadingPanelZoomPillTests {
    @Test("Na menor janela a pílula de zoom não cabe ao lado do painel de leitura e fica no canto; numa janela comum, ao lado")
    func zoomPillBesidePanel() {
        // 520 pt é a largura mínima da janela; a pílula do PDF mede uns 270 pt.
        #expect(!ReadingPanel.fitsZoomPillBeside(pillWidth: 270, contentWidth: 520))
        #expect(ReadingPanel.fitsZoomPillBeside(pillWidth: 270, contentWidth: 1_000))
        // No limite: 336 do painel + 270 da pílula + 12 de margem de cada lado.
        #expect(ReadingPanel.fitsZoomPillBeside(pillWidth: 270, contentWidth: 630))
        #expect(!ReadingPanel.fitsZoomPillBeside(pillWidth: 270, contentWidth: 629))
    }
}
