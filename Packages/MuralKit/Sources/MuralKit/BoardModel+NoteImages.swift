import Foundation

extension BoardModel {
    /// Muda a largura da imagem `source` da nota para `percent` % da coluna, reescrevendo o título da linha Markdown
    /// (`NoteImageMarkup.resizing`). Como em `toggleNoteTask`, só uma linha muda: as frases curtas guardadas continuam valendo.
    /// - Returns: `false`, sem alterar nada, se o cartão não é uma nota ou a imagem não está no texto ou já tem esse tamanho.
    @discardableResult
    public func resizeNoteImage(_ itemID: UUID, source: String, toPercent percent: Int) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard let text = item(id: itemID)?.text,
            let resized = NoteImageMarkup.resizing(source: source, toPercent: percent, in: text)
        else { return false }
        return replaceNoteText(itemID, from: text, to: resized)
    }

    /// Troca o texto da nota por `target` se ele ainda é `current` (o desfazer do tamanho da imagem não pode passar por cima de
    /// uma edição feita depois). As frases curtas guardadas acompanham, como em `toggleNoteTask`.
    @discardableResult
    public func replaceNoteText(_ itemID: UUID, from current: String, to target: String) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.kind == .text, item.text == current else { return false }
        if let record = item.keySentences, record.matches(current) {
            item.keySentences = record.rehashed(for: target)
        }
        item.text = target
        board.update(item)
        persist()
        return true
    }
}
