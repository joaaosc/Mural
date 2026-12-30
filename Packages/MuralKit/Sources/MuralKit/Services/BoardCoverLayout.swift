import Foundation

/// Enquadramento da capa de um mural: o mural inteiro, reduzido e centralizado na capa.
///
/// Não desenha nada. Diz o que entra na capa e como levar um ponto do mural para ela, para quem desenha e para os
/// testes usarem a mesma conta. Contam os cartões soltos, os textos livres e a tinta; o que está dentro de pastas não entra.
public struct BoardCoverLayout: Equatable, Sendable {
    /// Cartões soltos desenhados, na ordem do mural.
    public let items: [BoardItem]
    /// Tamanho desenhado de cada cartão, alinhado por índice com `items`.
    public let itemSizes: [BoardSize]
    public let freeTexts: [BoardFreeText]
    /// Tamanho desenhado de cada texto livre, alinhado por índice com `freeTexts`.
    public let freeTextSizes: [BoardSize]
    /// Os diagramas, na ordem do mural; só os que têm ao menos um nó (têm caixa).
    public let diagrams: [BoardDiagram]
    /// Os traços de tinta, na ordem do mural (o último fica por cima). A tinta não fica em pastas: entra inteira.
    public let strokes: [InkStroke]
    /// A caixa da tinta, com a largura dos traços (`InkGeometry.boundingRect`), em pontos do mural; `nil` sem traços.
    public let inkBounds: BoardRect?
    /// Pontos da capa por ponto do mural.
    public let scale: Double
    /// Canto superior esquerdo do conteúdo (menor x e menor y entre cartões, textos e tinta), em pontos do mural.
    public let contentOrigin: BoardPoint
    /// Onde `contentOrigin` cai na capa; é o que deixa o conteúdo centralizado.
    public let coverOrigin: BoardPoint

    public var isEmpty: Bool { items.isEmpty && freeTexts.isEmpty && strokes.isEmpty && diagrams.isEmpty }

    /// Calcula o enquadramento de `board` numa capa de `coverWidth` × `coverHeight` pontos.
    ///
    /// O retângulo de cada cartão e de cada texto livre é a posição mais o tamanho de `BoardLayout.size(of:)`: o padrão do
    /// tipo (para o texto livre, `BoardLayout.freeTextSize`) ou o que a pessoa escolheu; o texto livre que não cabe na
    /// caixa cresce como no mural (`BoardLayout.displayedFreeTextSize`). A escala cabe o conteúdo
    /// na capa menos `padding` em cada lado (no mínimo 1 ponto de área útil) e nunca passa de `maximumScale`, para um mural
    /// pequeno não ser ampliado. A tinta entra pela caixa dela, com a largura dos traços: um mural só com tinta tem capa. Um
    /// mural vazio fica com `maximumScale` e as duas origens em zero.
    /// - Parameter maximumItems: com mais cartões soltos que isto, ficam os mais recentes (`createdAt`); em empate vale
    ///   a ordem do mural, e os que ficam mantêm a ordem em que estavam. Os textos livres não têm limite.
    public static func make(
        for board: Board, coverWidth: Double, coverHeight: Double,
        padding: Double = 12, maximumScale: Double = 0.6, maximumItems: Int = 200
    ) -> BoardCoverLayout {
        let items = mostRecent(board.rootItems, limit: maximumItems)
        let freeTexts = board.freeTexts
        let inkBounds = InkGeometry.boundingRect(of: board.ink)
        let strokes = inkBounds == nil ? [] : board.ink
        let diagrams = board.diagrams.filter { $0.bounds != nil }
        guard !items.isEmpty || !freeTexts.isEmpty || !strokes.isEmpty || !diagrams.isEmpty else {
            return BoardCoverLayout(
                items: [], itemSizes: [], freeTexts: [], freeTextSizes: [], diagrams: [], strokes: [], inkBounds: nil, scale: maximumScale,
                contentOrigin: .zero, coverOrigin: .zero)
        }

        var itemSizes: [BoardSize] = []
        itemSizes.reserveCapacity(items.count)
        var freeTextSizes: [BoardSize] = []
        freeTextSizes.reserveCapacity(freeTexts.count)
        var minX = Double.infinity
        var minY = Double.infinity
        var maxX = -Double.infinity
        var maxY = -Double.infinity
        for item in items {
            let rawSize = BoardLayout.size(of: item)
            let size = BoardSize(width: rawSize.width, height: rawSize.height)
            itemSizes.append(size)
            minX = min(minX, item.position.x)
            minY = min(minY, item.position.y)
            maxX = max(maxX, item.position.x + size.width)
            maxY = max(maxY, item.position.y + size.height)
        }
        for text in freeTexts {
            let rawSize = BoardLayout.size(of: text)
            let size = BoardLayout.displayedFreeTextSize(of: text.text, in: BoardSize(width: rawSize.width, height: rawSize.height))
            freeTextSizes.append(size)
            minX = min(minX, text.position.x)
            minY = min(minY, text.position.y)
            maxX = max(maxX, text.position.x + size.width)
            maxY = max(maxY, text.position.y + size.height)
        }
        for diagram in diagrams {
            guard let bounds = diagram.bounds else { continue }
            minX = min(minX, bounds.minX)
            minY = min(minY, bounds.minY)
            maxX = max(maxX, bounds.maxX)
            maxY = max(maxY, bounds.maxY)
        }
        if let inkBounds {
            minX = min(minX, inkBounds.minX)
            minY = min(minY, inkBounds.minY)
            maxX = max(maxX, inkBounds.maxX)
            maxY = max(maxY, inkBounds.maxY)
        }

        let contentWidth = maxX - minX
        let contentHeight = maxY - minY
        let usableWidth = max(coverWidth - 2 * padding, 1)
        let usableHeight = max(coverHeight - 2 * padding, 1)
        let scale = min(usableWidth / contentWidth, usableHeight / contentHeight, maximumScale)
        return BoardCoverLayout(
            items: items,
            itemSizes: itemSizes,
            freeTexts: freeTexts,
            freeTextSizes: freeTextSizes,
            diagrams: diagrams,
            strokes: strokes,
            inkBounds: inkBounds,
            scale: scale,
            contentOrigin: BoardPoint(x: minX, y: minY),
            coverOrigin: BoardPoint(x: (coverWidth - contentWidth * scale) / 2, y: (coverHeight - contentHeight * scale) / 2))
    }

    /// Onde um ponto do mural cai na capa.
    public func coverPoint(for point: BoardPoint) -> BoardPoint {
        BoardPoint(
            x: coverOrigin.x + (point.x - contentOrigin.x) * scale,
            y: coverOrigin.y + (point.y - contentOrigin.y) * scale)
    }

    /// Os `limit` cartões de `createdAt` mais recente, na ordem em que estavam; em empate de data fica o que vem antes.
    private static func mostRecent(_ items: [BoardItem], limit: Int) -> [BoardItem] {
        let limit = max(limit, 0)
        guard items.count > limit else { return items }
        return items.enumerated()
            .sorted { lhs, rhs in
                lhs.element.createdAt == rhs.element.createdAt ? lhs.offset < rhs.offset : lhs.element.createdAt > rhs.element.createdAt
            }
            .prefix(limit)
            .sorted { $0.offset < $1.offset }
            .map(\.element)
    }
}
