import Foundation

extension BoardModel {
    /// Muda a largura da imagem `source` da nota para `percent` % da coluna, reescrevendo o título da linha Markdown
    /// (`NoteImageMarkup.resizing`). Como em `toggleNoteTask`, só uma linha muda: as frases curtas guardadas continuam valendo.
    /// - Returns: `false`, sem alterar nada, se o cartão não é uma nota ou a imagem não está no texto ou já tem esse tamanho.
    @discardableResult
    public func resizeNoteImage(_ itemID: UUID, source: String, toPercent percent: Int) -> Bool {
        guard !isReadOnly else { return refuseEdit(false) }
        guard var item = item(id: itemID), item.kind == .text, let text = item.text,
            let resized = NoteImageMarkup.resizing(source: source, toPercent: percent, in: text)
        else { return false }
        if let record = item.keySentences, record.matches(text) {
            item.keySentences = record.rehashed(for: resized)
        }
        item.text = resized
        board.update(item)
        persist()
        return true
    }
}
