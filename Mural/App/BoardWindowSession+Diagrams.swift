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

    /// Com o consentimento da pessoa, tira os diagramas que não puderam ser lidos e volta a gravar o mural. Não entra no desfazer:
    /// o que não foi lido não tem como voltar.
    // shortcut: se sobram diagramas legíveis, a igualdade do mural não vê a diferença e o arquivo só perde os ilegíveis na próxima
    // mudança de conteúdo (reabrir antes disso mostra o aviso de novo); trocar quando `BoardSession.update` contar os ilegíveis.
    @discardableResult
    func discardUnreadableDiagrams() -> Bool {
        guard !isClosed, let model, model.discardUnreadableDiagrams() else { return false }
        captureBoardIfNeeded()
        return true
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

    /// Marca um diagrama do mural solto (o clique nele) ou tira a marcação (`nil`).
    func selectDiagram(_ id: UUID?) {
        guard let id else {
            if selectedDiagramID != nil { selectedDiagramID = nil }
            return
        }
        guard !isClosed, path.isEmpty, model?.board.diagrams.contains(where: { $0.id == id }) == true, selectedDiagramID != id
        else { return }
        selectedDiagramID = id
    }

    /// Apaga o diagrama marcado (⌫). `false` quando não há um, e ⌫ segue para os cartões.
    @discardableResult
    func deleteSelectedDiagram() -> Bool {
        guard let id = selectedDiagramID, model?.board.diagrams.contains(where: { $0.id == id }) == true else { return false }
        deleteDiagram(id)
        selectedDiagramID = nil
        return true
    }
}
