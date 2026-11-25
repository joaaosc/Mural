import CoreGraphics
import Foundation
import MuralDiagram
import MuralKit
import Testing

@testable import Mural

/// Mover o diagrama do mural sem arrastar: as ações de mover do VoiceOver gravam pelo mesmo caminho do fim do arrasto.
@Suite("Mover o diagrama sem arrastar")
@MainActor
struct DiagramNudgeTests {
    private func makeItem(
        _ board: BoardDiagram, onUpdate: ((BoardDiagram, DiagramChange) -> Void)?
    ) -> DiagramCanvasItem {
        DiagramCanvasItem(item: board, coordinateSpace: "teste", onUpdate: onUpdate, onDelete: nil)
    }

    @Test("Mover por um passo grava a posição nova como \"Mover Diagrama\"")
    func nudgeWritesTheNewPosition() throws {
        let original = BoardDiagram(
            position: BoardPoint(x: 100, y: 200), diagram: Diagram(nodes: [.init(id: "A", label: "A")]))
        var received: [(BoardDiagram, DiagramChange)] = []
        let item = makeItem(original) { received.append(($0, $1)) }

        item.nudge(by: NudgeDirection.right.offset(step: NudgeDirection.accessibilityStep))
        item.nudge(by: NudgeDirection.up.offset(step: NudgeDirection.accessibilityStep))

        try #require(received.count == 2)
        #expect(received[0].0.position == BoardPoint(x: 140, y: 200))
        #expect(received[1].0.position == BoardPoint(x: 100, y: 160))
        #expect(received.allSatisfy { $0.1 == .move && $0.1.undoName == "Mover Diagrama" })
        #expect(received.allSatisfy { $0.0.id == original.id && $0.0.diagram == original.diagram }, "só a posição muda")
    }

    @Test("Sem permissão de edição nada é gravado")
    func readOnlyDoesNothing() {
        let item = makeItem(BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "A")])), onUpdate: nil)
        item.nudge(by: CGSize(width: 40, height: 0))
    }
}
