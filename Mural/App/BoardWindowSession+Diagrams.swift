import Foundation
import MuralDiagram
import MuralKit

extension BoardWindowSession {
    func addDiagram(_ diagram: Diagram, at position: BoardPoint, undoName: String = "Adicionar Diagrama") -> Bool {
        guard acceptsNewContent, path.isEmpty, let model else { return false }
        let item = BoardDiagram(position: position, diagram: diagram)
        let changed = recordUndo(undoName, diagrams: [item.id]) { model.addDiagram(item) }
        if changed { captureBoardIfNeeded() }
        return changed
    }

    func updateDiagram(_ item: BoardDiagram, change: DiagramChange = .edit) {
        guard !isClosed, let model,
            recordUndo(change.undoName, diagrams: [item.id], { model.updateDiagram(item) })
        else { return }
        captureBoardIfNeeded()
    }

    /// Uma cópia do diagrama, um pouco deslocada, como entrada única de desfazer.
    func duplicateDiagram(_ item: BoardDiagram) {
        let offset = 40.0
        _ = addDiagram(
            item.diagram, at: BoardPoint(x: item.position.x + offset, y: item.position.y + offset), undoName: "Duplicar Diagrama")
    }

    func deleteDiagram(_ id: UUID) {
        guard !isClosed, let model,
            recordUndo("Apagar Diagrama", diagrams: [id], { model.deleteDiagram(id: id) })
        else { return }
        captureBoardIfNeeded()
    }
}
