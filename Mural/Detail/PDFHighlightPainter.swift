import AppKit
import MuralKit
import PDFKit

/// Um destaque como o painel de leitura o mostra: o que o mural guarda, o rótulo da página e se o trecho foi achado no documento.
struct ReadingHighlightEntry: Equatable, Identifiable, Sendable {
    let highlight: PDFHighlight
    /// Como o próprio PDF chama a página ("iv", "12"); sem rótulo, o número dela.
    let pageLabel: String
    /// Falso quando o texto do PDF não bate mais com o trecho marcado: o destaque não é pintado.
    let isLocated: Bool

    var id: UUID { highlight.id }
}

/// Mantém as anotações de destaque do documento aberto iguais à lista do cartão, que é a fonte (`BoardItem.highlights`).
///
/// A cada lista nova só muda o que mudou, pelo `id`: o destaque novo ganha a anotação, o apagado perde a dele, a troca de cor
/// pinta a mesma anotação de outra cor. Nada é recriado em massa, então desfazer ou uma mudança vinda do iCloud não fazem a
/// página piscar. As anotações ficam só na memória: o arquivo do PDF nunca é regravado.
@MainActor
final class PDFHighlightPainter {
    private struct Placed {
        var highlight: PDFHighlight
        let annotation: PDFAnnotation?
        let page: PDFPage?
    }

    private var placed: [UUID: Placed] = [:]
    /// O documento em que as anotações estão; fraco, para um documento trocado (outra página, tentar de novo) não ficar preso aqui.
    private weak var document: PDFDocument?
    private var applied: [PDFHighlight] = []

    /// Pinta a lista no documento. Devolve as linhas do painel, ou `nil` quando nada mudou desde a última vez.
    func apply(_ highlights: [PDFHighlight], to document: PDFDocument?) -> [ReadingHighlightEntry]? {
        guard let document else {
            let changed = self.document != nil || !placed.isEmpty
            self.document = nil
            placed = [:]
            applied = highlights
            return changed ? [] : nil
        }
        if document !== self.document {
            // As anotações antigas eram de outro documento, que já saiu da view.
            placed = [:]
            self.document = document
        } else if highlights == applied {
            return nil
        }
        applied = highlights
        let wanted = Set(highlights.map(\.id))
        for (id, entry) in placed where !wanted.contains(id) {
            remove(entry)
            placed[id] = nil
        }
        for highlight in highlights {
            if let current = placed[highlight.id] {
                if current.highlight == highlight { continue }
                if Self.samePlace(current.highlight, highlight) {
                    // Só a cor (ou a data) mudou: a mesma anotação, outra tinta.
                    current.annotation?.color = PDFHighlightGeometry.ink(highlight.color)
                    placed[highlight.id]?.highlight = highlight
                    continue
                }
                remove(current)
            }
            placed[highlight.id] = place(highlight, in: document)
        }
        return highlights.map { highlight in
            ReadingHighlightEntry(
                highlight: highlight, pageLabel: Self.pageLabel(highlight.page, in: document),
                isLocated: placed[highlight.id]?.annotation != nil)
        }
    }

    /// Os destaques pintados que a seleção toca, em qualquer página dela.
    func highlightIDs(touching selection: PDFSelection?, in document: PDFDocument?) -> Set<UUID> {
        guard let selection, let document, document === self.document else { return [] }
        var ids = Set<UUID>()
        for page in selection.pages {
            let index = document.index(for: page)
            for rangeIndex in 0..<selection.numberOfTextRanges(on: page) {
                let range = selection.range(at: rangeIndex, on: page)
                guard range.location != NSNotFound, range.length > 0 else { continue }
                for (id, entry) in placed where entry.annotation != nil && entry.highlight.page == index {
                    let marked = NSRange(location: entry.highlight.start, length: entry.highlight.length)
                    if NSIntersectionRange(range, marked).length > 0 { ids.insert(id) }
                }
            }
        }
        return ids
    }

    /// O destaque dono da anotação (o clique com o botão direito em cima de um trecho pintado).
    func highlightID(for annotation: PDFAnnotation) -> UUID? {
        placed.first { $0.value.annotation === annotation }?.key
    }

    /// O destaque pintado, como o mural o guarda.
    func highlight(_ id: UUID) -> PDFHighlight? {
        placed[id]?.highlight
    }

    /// Tira as anotações do documento (a página fechou).
    func removeAll() {
        placed.values.forEach(remove)
        placed = [:]
        applied = []
        document = nil
    }

    private func place(_ highlight: PDFHighlight, in document: PDFDocument) -> Placed {
        guard let selection = PDFHighlightGeometry.locate(highlight, in: document),
            let page = document.page(at: highlight.page),
            let annotation = PDFHighlightGeometry.annotation(for: highlight, selection: selection, on: page)
        else { return Placed(highlight: highlight, annotation: nil, page: nil) }
        page.addAnnotation(annotation)
        return Placed(highlight: highlight, annotation: annotation, page: page)
    }

    private func remove(_ entry: Placed) {
        guard let annotation = entry.annotation else { return }
        entry.page?.removeAnnotation(annotation)
    }

    private static func samePlace(_ lhs: PDFHighlight, _ rhs: PDFHighlight) -> Bool {
        lhs.page == rhs.page && lhs.start == rhs.start && lhs.length == rhs.length && lhs.text == rhs.text
    }

    private static func pageLabel(_ index: Int, in document: PDFDocument) -> String {
        guard index >= 0, index < document.pageCount, let label = document.page(at: index)?.label, !label.isEmpty else {
            // O índice vem do arquivo do mural: no maior inteiro, somar 1 encerraria o app.
            return "\(index == .max ? index : index + 1)"
        }
        return label
    }
}
