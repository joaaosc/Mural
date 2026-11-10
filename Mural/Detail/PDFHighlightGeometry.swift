import AppKit
import MuralKit
import PDFKit

/// A ponte entre o que a pessoa seleciona no PDF, o `PDFHighlight` que o mural guarda e a anotação que o `PDFView` desenha.
///
/// O intervalo de um destaque é contado no texto da página como o PDFKit o entrega (`PDFPage.string`, em unidades de `NSString`),
/// o mesmo de `PDFSelection.range(at:on:)` e `PDFPage.selection(for:)`: a ida e a volta usam a mesma régua.
@MainActor
enum PDFHighlightGeometry {
    /// As cores oferecidas nos menus, nesta ordem. O laranja continua sendo desenhado se vier de outro Mac, mas não é oferecido:
    /// quatro cores sóbrias bastam para separar assuntos sem virar arco-íris.
    static let choices: [StickyColor] = [.yellow, .green, .blue, .pink]

    /// A tinta do destaque sobre a página. O PDFKit desenha o destaque por multiplicação sobre o papel, que é sempre branco (no
    /// claro e no escuro), então a cor é a mesma nos dois modos; a transparência deixa o texto preto por baixo legível.
    nonisolated static func ink(_ color: StickyColor) -> NSColor {
        switch color {
        case .yellow: NSColor(srgbRed: 1.00, green: 0.84, blue: 0.20, alpha: 0.45)
        case .green: NSColor(srgbRed: 0.42, green: 0.82, blue: 0.42, alpha: 0.40)
        case .blue: NSColor(srgbRed: 0.40, green: 0.66, blue: 1.00, alpha: 0.40)
        case .pink: NSColor(srgbRed: 1.00, green: 0.52, blue: 0.68, alpha: 0.40)
        case .orange: NSColor(srgbRed: 1.00, green: 0.62, blue: 0.26, alpha: 0.42)
        }
    }

    /// A amostra da cor nos menus e na lista: a mesma tinta, opaca, visível sobre o vidro claro e o escuro.
    nonisolated static func swatch(_ color: StickyColor) -> NSColor {
        ink(color).withAlphaComponent(1)
    }

    // MARK: Seleção → destaque

    /// Um destaque por trecho contínuo da seleção em cada página (uma seleção que atravessa páginas vira um por página). Trechos
    /// só de espaços ficam de fora: não há o que marcar. O que `covered` (destaques já pintados) já cobre também fica de fora: uma
    /// seleção que engloba um destaque e texto solto ganha destaque só no texto solto.
    static func highlights(
        from selection: PDFSelection, in document: PDFDocument, color: StickyColor, excluding covered: [PDFHighlight] = [],
        now: Date = .now
    ) -> [PDFHighlight] {
        var result: [PDFHighlight] = []
        for page in selection.pages {
            let index = document.index(for: page)
            guard index != NSNotFound, let text = page.string.map({ $0 as NSString }) else { continue }
            let alreadyMarked = covered.filter { $0.page == index }.map { NSRange(location: $0.start, length: $0.length) }
            for rangeIndex in 0..<selection.numberOfTextRanges(on: page) {
                let selected = selection.range(at: rangeIndex, on: page)
                guard selected.location != NSNotFound, selected.length > 0, NSMaxRange(selected) <= text.length else { continue }
                for range in subtracting(alreadyMarked, from: selected) {
                    let piece = text.substring(with: range)
                    guard !piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                    result.append(
                        PDFHighlight(
                            page: index, start: range.location, length: range.length, color: color, createdAt: now,
                            text: String(piece.prefix(PDFHighlight.maximumTextLength))))
                }
            }
        }
        return result
    }

    /// O que sobra de `range` depois de tirar os intervalos `covered` (em qualquer ordem, podendo se sobrepor), em pedaços
    /// contínuos e na ordem do texto. Intervalo que só encosta na ponta não corta nada.
    nonisolated static func subtracting(_ covered: [NSRange], from range: NSRange) -> [NSRange] {
        var remaining: [NSRange] = []
        var cursor = range.location
        let end = NSMaxRange(range)
        for cover in covered.sorted(by: { $0.location < $1.location }) {
            if cover.location >= end { break }
            if NSMaxRange(cover) <= cursor { continue }
            if cover.location > cursor { remaining.append(NSRange(location: cursor, length: cover.location - cursor)) }
            cursor = max(cursor, NSMaxRange(cover))
            if cursor >= end { return remaining }
        }
        if cursor < end { remaining.append(NSRange(location: cursor, length: end - cursor)) }
        return remaining
    }

    /// A seleção tem algum caractere que não é espaço? Para no primeiro trecho achado, sem montar o texto da seleção inteira
    /// (`PDFSelection.string` junta todas as páginas: num ⌘A de um livro isso se repetia a cada evento de seleção).
    static func hasText(_ selection: PDFSelection?) -> Bool {
        guard let selection else { return false }
        for page in selection.pages {
            guard let text = page.string.map({ $0 as NSString }) else { continue }
            for rangeIndex in 0..<selection.numberOfTextRanges(on: page) {
                let range = selection.range(at: rangeIndex, on: page)
                guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= text.length else { continue }
                if text.substring(with: range).contains(where: { !$0.isWhitespace }) { return true }
            }
        }
        return false
    }

    // MARK: Destaque → lugar no documento

    /// A seleção do trecho marcado, ou `nil` quando o documento não tem mais aquele texto ali (página que não existe, intervalo
    /// fora do texto ou trecho diferente do que foi marcado): um destaque assim não é pintado, para não marcar o lugar errado.
    static func locate(_ highlight: PDFHighlight, in document: PDFDocument) -> PDFSelection? {
        guard highlight.page >= 0, highlight.page < document.pageCount, let page = document.page(at: highlight.page),
            let text = page.string.map({ $0 as NSString }),
            highlight.start >= 0, highlight.length > 0, highlight.start <= text.length - highlight.length
        else { return nil }
        let range = NSRange(location: highlight.start, length: highlight.length)
        guard String(text.substring(with: range).prefix(PDFHighlight.maximumTextLength)) == highlight.text else { return nil }
        return page.selection(for: range)
    }

    /// A anotação de destaque do trecho: um retângulo por linha, juntos num `bounds` só, com os quatro pontos de cada linha na
    /// ordem que o PDF pede (alto-esquerda, alto-direita, baixo-esquerda, baixo-direita), RELATIVOS à origem do `bounds`.
    /// Nunca vai para o arquivo: mora só na memória do documento aberto.
    static func annotation(for highlight: PDFHighlight, selection: PDFSelection, on page: PDFPage) -> PDFAnnotation? {
        let lines = selection.selectionsByLine().map { $0.bounds(for: page) }.filter { !$0.isEmpty && !$0.isNull }
        guard let first = lines.first else { return nil }
        let bounds = lines.dropFirst().reduce(first) { $0.union($1) }
        let annotation = PDFAnnotation(bounds: bounds, forType: .highlight, withProperties: nil)
        annotation.quadrilateralPoints = quadrilateralPoints(of: lines, relativeTo: bounds.origin)
        annotation.color = ink(highlight.color)
        return annotation
    }

    static func quadrilateralPoints(of lines: [CGRect], relativeTo origin: CGPoint) -> [NSValue] {
        lines.flatMap { line in
            [
                CGPoint(x: line.minX, y: line.maxY), CGPoint(x: line.maxX, y: line.maxY),
                CGPoint(x: line.minX, y: line.minY), CGPoint(x: line.maxX, y: line.minY),
            ].map { NSValue(point: CGPoint(x: $0.x - origin.x, y: $0.y - origin.y)) }
        }
    }
}
