import Foundation

/// Contas da paginação do leitor de livros, sem WebKit.
///
/// O capítulo é dividido em colunas CSS da largura de uma página; a área visível mostra `pagesPerSpread` delas (uma ou duas,
/// lado a lado), e virar a página rola a largura visível inteira. As páginas contam a partir de 0 e a leitura sempre para no
/// começo de uma página dupla.
public enum BookPagination {
    /// Teto de páginas de um capítulo: uma medida absurda do WebKit não vira um laço de milhões de páginas.
    public static let maxPages = 100_000

    /// Quantas páginas tem o capítulo. `scrollWidth` é a largura de rolagem medida (o WebKit não conta a margem do fim) e
    /// `viewportWidth`, a largura visível. Nunca menos que uma página dupla.
    public static func pageCount(scrollWidth: Double, viewportWidth: Double, pagesPerSpread: Int) -> Int {
        let perSpread = boundedSpreadSize(pagesPerSpread)
        guard scrollWidth.isFinite, viewportWidth.isFinite, viewportWidth > 0 else { return perSpread }
        let pageWidth = viewportWidth / Double(perSpread)
        guard pageWidth > 0 else { return perSpread }
        // Menos 1 pt: a largura que sobra de arredondamento não abre uma página vazia.
        let pages = ((max(scrollWidth, viewportWidth) - 1) / pageWidth).rounded(.up)
        return max(perSpread, Int(min(pages, Double(maxPages))))
    }

    /// Primeira página da página dupla que contém `page`.
    public static func spreadStart(of page: Int, pagesPerSpread: Int) -> Int {
        let perSpread = boundedSpreadSize(pagesPerSpread)
        let page = max(0, page)
        return page - page % perSpread
    }

    /// Posição gravada: a fração do capítulo que já ficou para trás (0 no começo).
    public static func fraction(page: Int, pageCount: Int) -> Double {
        guard pageCount > 0 else { return 0 }
        let pageCount = min(pageCount, maxPages)
        return min(max(Double(page) / Double(pageCount), 0), 1)
    }

    /// A página (começo da página dupla) que mostra a fração gravada, mesmo que o total tenha mudado (outra largura, outro
    /// tamanho de letra).
    public static func page(forFraction fraction: Double, pageCount: Int, pagesPerSpread: Int) -> Int {
        guard pageCount > 0 else { return 0 }
        let pageCount = min(pageCount, maxPages)
        let fraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        // A folga desfaz o erro de ponto flutuante: 3/7 × 7 não pode virar 2,999… e cair na página 2.
        let page = min(Int((fraction * Double(pageCount) + 1e-6).rounded(.down)), pageCount - 1)
        return spreadStart(of: page, pagesPerSpread: pagesPerSpread)
    }

    /// Deslocamento horizontal que mostra a página dupla de `page`.
    public static func scrollOffset(page: Int, viewportWidth: Double, pagesPerSpread: Int) -> Double {
        let perSpread = boundedSpreadSize(pagesPerSpread)
        let width = viewportWidth.isFinite ? max(0, viewportWidth) : 0
        return Double(spreadStart(of: page, pagesPerSpread: perSpread) / perSpread) * width
    }

    /// A página que o deslocamento mostra (um link interno do livro pode ter rolado a página por conta própria).
    public static func page(atScrollOffset offset: Double, viewportWidth: Double, pagesPerSpread: Int, pageCount: Int) -> Int {
        let perSpread = boundedSpreadSize(pagesPerSpread)
        guard offset.isFinite, viewportWidth.isFinite, viewportWidth > 0 else { return 0 }
        let maxSpread = maxPages / perSpread
        let spread = Int(min((max(0, offset) / viewportWidth).rounded(), Double(maxSpread)))
        let lastPage = min(max(pageCount, 1), maxPages) - 1
        return min(spread * perSpread, spreadStart(of: lastPage, pagesPerSpread: perSpread))
    }

    /// A página (começo da página dupla) que contém a posição `offset`, em pontos a partir do começo do capítulo: é onde um elemento
    /// do livro (âncora do sumário) aparece. Diferente de `page(atScrollOffset:...)`, que acha a página MAIS PRÓXIMA da rolagem de
    /// agora (arredonda), esta acha a que CONTÉM o ponto (trunca).
    public static func page(containingOffset offset: Double, viewportWidth: Double, pagesPerSpread: Int, pageCount: Int) -> Int {
        let perSpread = boundedSpreadSize(pagesPerSpread)
        guard offset.isFinite, viewportWidth.isFinite, viewportWidth > 0, pageCount > 0 else { return 0 }
        let pageWidth = viewportWidth / Double(perSpread)
        guard pageWidth > 0 else { return 0 }
        // A folga desfaz o arredondamento de ponto flutuante: uma âncora no começo exato de uma coluna fica nela.
        let page = Int(min((max(0, offset) / pageWidth + 1e-6).rounded(.down), Double(min(pageCount, maxPages) - 1)))
        return spreadStart(of: page, pagesPerSpread: perSpread)
    }

    private static func boundedSpreadSize(_ pagesPerSpread: Int) -> Int {
        min(max(1, pagesPerSpread), maxPages)
    }

    /// Para onde a leitura vai ao avançar ou voltar uma página dupla.
    public enum Move: Equatable, Sendable {
        case page(Int)
        /// Outro capítulo, no começo ou (voltando) na última página dupla.
        case chapter(Int, atEnd: Bool)
        /// Já está no começo ou no fim do livro.
        case none
    }

    public static func move(
        forward: Bool, page: Int, pageCount: Int, pagesPerSpread: Int, chapter: Int, chapterCount: Int
    ) -> Move {
        let perSpread = boundedSpreadSize(pagesPerSpread)
        let pageCount = min(max(0, pageCount), maxPages)
        let chapterCount = max(0, chapterCount)
        let start = spreadStart(of: min(max(page, 0), maxPages - 1), pagesPerSpread: perSpread)
        if forward {
            if start < pageCount, perSpread < pageCount - start { return .page(start + perSpread) }
            return chapter >= 0 && chapter < chapterCount - 1 ? .chapter(chapter + 1, atEnd: false) : .none
        }
        if start > 0 { return .page(start - perSpread) }
        return chapter > 0 && chapter < chapterCount ? .chapter(chapter - 1, atEnd: true) : .none
    }
}
