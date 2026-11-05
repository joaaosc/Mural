import Foundation
import MuralKit

extension BoardWindowSession {
    /// Muda a largura de uma imagem da nota aberta na leitura, com uma entrada de desfazer ("Redimensionar Imagem").
    /// Recusa em mural só para ver, com a nota em edição (o rascunho é a fonte do texto) ou fora do mural.
    /// - Returns: `true` se o texto mudou.
    @discardableResult
    func resizeNoteImage(_ itemID: UUID, source: String, toPercent percent: Int) -> Bool {
        guard canEdit, let model, editingItemID != itemID, noteDrafts[itemID] == nil,
            let before = model.item(id: itemID)?.text
        else { return false }
        let open = openStretchIDs(for: itemID, source: before)
        let changed = recordUndo("Redimensionar Imagem", items: [itemID]) {
            model.resizeNoteImage(itemID, source: source, toPercent: percent)
        }
        guard changed else { return false }
        if !open.isEmpty, let updated = model.item(id: itemID)?.text {
            recordOpenStretches(Set(open), for: itemID, source: updated)
        }
        captureBoardIfNeeded()
        return true
    }
}
