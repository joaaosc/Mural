import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Grade magnética do mural")
@MainActor
struct BoardGridTests {
    @Test("A atração independe em cada eixo e acompanha o zoom")
    func snapTolerance() {
        let origin = BoardPoint(x: -22, y: 21)
        let raw = CGSize(width: 6, height: 10)
        #expect(BoardGrid.snappedTranslation(raw, from: origin, zoom: 1) == CGSize(width: 2, height: 10))
        #expect(BoardGrid.snappedTranslation(raw, from: origin, zoom: 2.5) == raw)
        #expect(BoardGrid.snappedTranslation(raw, from: origin, zoom: 0.4) == CGSize(width: 2, height: 10))
    }

    @Test("O cartão sob o cursor ancora a seleção e o deslocamento respeita a borda dos outros cartões")
    func groupUsesOneTranslation() {
        let draggedID = UUID()
        let position = BoardPoint(x: -25, y: 33)
        let drag = CardDrag(
            id: draggedID, translation: .zero,
            origins: [draggedID: position, UUID(): BoardPoint(x: BoardLayout.maximumCoordinate - 7, y: 405)],
            tracker: nil, acceptedRootItems: [])

        let ordinary = CGSize(width: 3, height: 3)
        #expect(drag.movementTranslation(ordinary, from: position, gridZoom: nil) == ordinary)
        #expect(drag.movementTranslation(ordinary, from: position, gridZoom: 1) == CGSize(width: 5, height: 7))
        let edge = CGSize(width: 23, height: 3)
        #expect(drag.movementTranslation(edge, from: position, gridZoom: 1) == CGSize(width: 7, height: 7))
    }

    @Test("A busca de criação preserva a grade ao contornar um cartão ocupado", arguments: [ItemKind.text, .sticky, .folder])
    func creationAvoidsBlockedGridPosition(_ kind: ItemKind) throws {
        let anchor = BoardPoint(x: 183, y: 231)
        let aligned = BoardGrid.alignedCreationAnchor(anchor, for: kind)
        let occupied = BoardItem(kind: .sticky, title: "", position: BoardPoint(x: 60, y: 120))
        // Como o cartão nasce de fato: o post-it solto no mural tem o papel novo, maior que o padrão do tipo.
        let size =
            kind == .sticky
            ? (width: BoardLayout.newStickySize.width, height: BoardLayout.newStickySize.height) : BoardLayout.cardSize(for: kind)
        let position = try #require(BoardLayout.importPositions(sizes: [size], anchor: aligned, avoiding: [occupied]).first)
        #expect(position != BoardPoint(x: aligned.x - size.width / 2, y: aligned.y - size.height / 2))
        #expect(position.x.truncatingRemainder(dividingBy: BoardGrid.subdivision) == 0)
        #expect(position.y.truncatingRemainder(dividingBy: BoardGrid.subdivision) == 0)
    }
}
