import Foundation

/// A fração do capítulo em que a leitura parou na ÚLTIMA virada de página de verdade.
///
/// Refazer as colunas (janela redimensionada, texto maior) muda o total de páginas; se a fração fosse recalculada a partir da
/// página arredondada a cada refeita, a posição recuaria um pouco por vez e o recuo seria gravado. Aqui a fração só muda quando
/// a pessoa vira a página (ou o capítulo carrega); as refeitas apenas procuram, nela, a página do layout novo.
public struct BookReadingAnchor: Equatable, Sendable {
    public private(set) var fraction = 0.0

    public init() {}

    /// A leitura chegou à página `page` (virada de página, capítulo novo ou restauração): é a nova âncora.
    public mutating func record(page: Int, pageCount: Int) {
        fraction = BookPagination.fraction(page: page, pageCount: pageCount)
    }

    /// A página (começo da página dupla) que mostra a âncora num layout de `pageCount` páginas. Não muda a âncora.
    public func page(pageCount: Int, pagesPerSpread: Int) -> Int {
        BookPagination.page(forFraction: fraction, pageCount: pageCount, pagesPerSpread: pagesPerSpread)
    }
}
