import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// O mural tem folga à esquerda e acima da origem (`CanvasZoom.slack`): um cartão pode ir para lá, até o limite de
/// `BoardLayout.minimumCoordinate`, e o que mostra o mural inteiro (Ajustar à Janela, minimapa) o inclui.
@Suite("Cartões antes da origem do mural")
@MainActor
struct BoardBeforeOriginTests {
    private func makeModel(_ items: [BoardItem]) -> BoardModel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralBeforeOrigin-\(UUID().uuidString)")
        return BoardModel(board: Board(items: items), store: BoardStore(directory: directory), persistence: .deferred)
    }

    @Test("O limite dos cartões é a folga de 250 %, a mesma da tinta")
    func limitMatchesTheSlackAtMaximumZoom() {
        #expect(CGFloat(BoardLayout.minimumCoordinate) == -CanvasZoom.slack / CanvasZoom.range.upperBound)
        #expect(InkInputLayer.minimumCoordinate == CGFloat(BoardLayout.minimumCoordinate))
    }

    @Test("O arrasto do grupo passa da origem e para no limite do mural, como o cartão sozinho")
    func groupDragStopsAtTheLimit() {
        let drag = CardDrag(
            id: UUID(), translation: .zero,
            origins: [UUID(): BoardPoint(x: 100, y: 40), UUID(): BoardPoint(x: 400, y: 300)],
            tracker: nil, acceptedRootItems: [])
        #expect(drag.groupTranslation(CGSize(width: -400, height: -240.4)) == CGSize(width: -400, height: -240))
        // O cartão mais à esquerda e o mais acima param em −1 638: −1 638 − 100 e −1 638 − 40.
        #expect(drag.groupTranslation(CGSize(width: -9_000, height: -9_000)) == CGSize(width: -1_738, height: -1_678))
        // Um cartão que já estava além do limite não empurra o grupo para a direita.
        let beyond = CardDrag(
            id: UUID(), translation: .zero, origins: [UUID(): BoardPoint(x: -3_000, y: 0)], tracker: nil, acceptedRootItems: [])
        #expect(beyond.groupTranslation(CGSize(width: -10, height: 0)).width == 0)
        #expect(beyond.groupTranslation(CGSize(width: 25, height: 0)).width == 25)
    }

    @Test("Um cartão levado a (−300, −200) entra no Ajustar à Janela e na caixa do minimapa")
    func negativeCardEntersFitAndMinimap() throws {
        let far = BoardItem(kind: .sticky, title: "Longe", position: BoardPoint(x: 900, y: 700))
        let moved = BoardItem(kind: .sticky, title: "Acima", position: BoardPoint(x: 400, y: 400))
        let model = makeModel([far, moved])
        model.move(moved.id, to: BoardPoint(x: -300, y: -200))

        let geometry = try #require(CanvasZoom.geometry(of: model))
        #expect(geometry.bounds.minX == -300 && geometry.bounds.minY == -200)
        // O ajuste centra a caixa inteira: com o centro no meio dela, a janela de ajuste cobre o cartão de cima.
        let viewport = CGSize(width: 800, height: 600)
        let zoom = geometry.fitting(in: viewport)
        let shown = CGSize(width: viewport.width / zoom, height: viewport.height / zoom)
        let window = CGRect(
            x: geometry.center.x - shown.width / 2, y: geometry.center.y - shown.height / 2, width: shown.width, height: shown.height)
        let size = BoardLayout.cardSize(for: .sticky)
        #expect(window.contains(CGRect(x: -300, y: -200, width: size.width, height: size.height)))

        let minimap = try #require(MinimapContent(items: model.rootItems).bounds)
        #expect(minimap.minX == -300 && minimap.minY == -200)
        #expect(minimap.maxX == 900 + size.width && minimap.maxY == 700 + size.height)
    }
}
