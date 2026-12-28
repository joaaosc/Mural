import Foundation
import MuralKit

extension BoardWindowSession {
    private static var toggleTaskActionName: String {
        String(localized: "Alterar Tarefa", comment: "Nome da ação no menu Editar (Desfazer Alterar Tarefa)")
    }

    /// Marca ou desmarca a tarefa do bloco `segment`, a partir do texto que a página mostra, com entrada de desfazer.
    /// Os parágrafos abertos continuam abertos: só a caixa muda.
    func toggleNoteTask(_ itemID: UUID, segment: Int, source: String) {
        guard canEdit, let model, editingItemID != itemID, noteDrafts[itemID] == nil else { return }
        guard model.toggleNoteTask(itemID, segment: segment, in: source) else { return }
        if let updated = model.item(id: itemID)?.text {
            carryOpenStretches(of: itemID, from: source, to: updated)
            let actionName = Self.toggleTaskActionName
            registerNoteTextUndo(
                itemID,
                restoring: source,
                replacing: updated,
                actionName: actionName
            ) { isRedoing in
                isRedoing
                    ? String(
                        localized: "Nada para refazer em “\(actionName)”: o texto da nota mudou depois da tarefa.",
                        comment: "Aviso ao refazer: o valor é o nome da ação do menu Editar")
                    : String(
                        localized: "Nada para desfazer em “\(actionName)”: o texto da nota mudou depois da tarefa.",
                        comment: "Aviso ao desfazer: o valor é o nome da ação do menu Editar")
            }
        }
        captureBoardIfNeeded()
    }
}
