import Foundation
import MuralKit

extension BoardWindowSession {
    /// Troca as etiquetas com nome do cartão (a lista é normalizada pelo modelo) e agenda a gravação. Entra no desfazer
    /// como "Editar Etiquetas"; gravar a lista que o cartão já tem não faz nada.
    func setTags(_ tags: [String], for itemID: UUID) {
        guard !isClosed else { return }
        guard recordUndo("Editar Etiquetas", items: [itemID], { model?.setTags(tags, for: itemID) == true }) else {
            return
        }
        captureBoardIfNeeded()
    }
}
