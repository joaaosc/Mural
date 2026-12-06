import Foundation
import MuralKit

extension BoardWindowSession {
    /// Acrescenta os destaques ao cartão de PDF, como uma ação só no desfazer ("Desfazer Destacar"). Com `ids`, os destaques que a
    /// seleção tocava ganham `color` na MESMA ação: um ⌘Z desfaz o acréscimo e a troca de cor juntos. Passar do teto de
    /// `PDFHighlight.maximumCount` não marca nada e avisa, em vez de cortar calado o que a pessoa acabou de marcar.
    /// - Returns: `true` se os destaques entraram.
    @discardableResult
    func addHighlights(
        _ highlights: [PDFHighlight], to itemID: UUID, recoloring ids: Set<UUID> = [], as color: StickyColor? = nil
    ) -> Bool {
        guard !isClosed, !highlights.isEmpty, let item = model?.item(id: itemID), item.kind == .pdf else { return false }
        guard highlights.count <= PDFHighlight.maximumCount else {
            // Uma seleção só (um ⌘A num livro) já passa do teto: dizer "já tem 0 destaques" seria enganoso.
            notice = SessionNotice(
                title: String(localized: "Limite de destaques", comment: "Título do aviso de que o PDF passou do máximo de destaques"),
                message: String(
                    localized:
                        "A seleção tem \(highlights.count) trechos, e o máximo por PDF é \(PDFHighlight.maximumCount). Selecione um trecho menor e destaque por partes.",
                    comment:
                        "Aviso ao destacar um trecho grande demais: o primeiro valor é a quantidade de trechos da seleção, o segundo o máximo por PDF"
                ))
            return false
        }
        guard item.highlights.count + highlights.count <= PDFHighlight.maximumCount else {
            notice = SessionNotice(
                title: String(localized: "Limite de destaques", comment: "Título do aviso de que o PDF passou do máximo de destaques"),
                message: String(
                    localized:
                        "Este PDF já tem \(item.highlights.count) destaques, e o máximo é \(PDFHighlight.maximumCount). Remova algum na aba Destaques do painel de leitura para marcar outro trecho.",
                    comment:
                        "Aviso ao destacar num PDF que já tem o máximo: o primeiro valor é a quantidade de destaques do PDF, o segundo o máximo; «Destaques» é o nome de uma aba do painel de leitura"
                ))
            return false
        }
        let existing = item.highlights.map { highlight in
            guard let color, ids.contains(highlight.id) else { return highlight }
            var changed = highlight
            changed.color = color
            return changed
        }
        return commitHighlights(existing + highlights, of: itemID, named: "Destacar")
    }

    /// Tira os destaques do cartão ("Desfazer Remover Destaque").
    func removeHighlights(_ ids: Set<UUID>, from itemID: UUID) {
        guard !isClosed, let item = model?.item(id: itemID) else { return }
        let kept = item.highlights.filter { !ids.contains($0.id) }
        guard kept.count != item.highlights.count else { return }
        let removed = item.highlights.count - kept.count
        commitHighlights(kept, of: itemID, named: removed == 1 ? "Remover Destaque" : "Remover Destaques")
    }

    /// Pinta os destaques com outra cor ("Desfazer Mudar Cor do Destaque"); os que já têm a cor ficam como estão.
    func setHighlightColor(_ color: StickyColor, of ids: Set<UUID>, in itemID: UUID) {
        guard !isClosed, let item = model?.item(id: itemID) else { return }
        let recolored = item.highlights.map { highlight in
            guard ids.contains(highlight.id) else { return highlight }
            var changed = highlight
            changed.color = color
            return changed
        }
        commitHighlights(recolored, of: itemID, named: "Mudar Cor do Destaque")
    }

    @discardableResult
    private func commitHighlights(_ highlights: [PDFHighlight], of itemID: UUID, named name: LocalizedStringResource) -> Bool {
        guard recordUndo(name, items: [itemID], { model?.setHighlights(highlights, for: itemID) == true }) else { return false }
        captureBoardIfNeeded()
        return true
    }
}
