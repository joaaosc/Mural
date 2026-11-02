import Foundation

/// Contas de geometria dos traços de tinta, puras e independentes da interface: a caixa que um traço ocupa no mural e a redução
/// de pontos que mantém o arquivo pequeno.
public enum InkGeometry {
    /// A caixa que contém o traço inteiro: a linha central mais metade da largura para cada lado (a ponta redonda da linha passa
    /// do último ponto). `nil` para um traço sem pontos.
    public static func boundingRect(of stroke: InkStroke) -> BoardRect? {
        guard let first = stroke.points.first else { return nil }
        var minX = first.x
        var minY = first.y
        var maxX = first.x
        var maxY = first.y
        for point in stroke.points.dropFirst() {
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }
        let half = max(stroke.width, 0) / 2
        return BoardRect(x: minX - half, y: minY - half, width: maxX - minX + 2 * half, height: maxY - minY + 2 * half)
    }

    /// A caixa que contém todos os traços; `nil` quando nenhum tem pontos.
    public static func boundingRect(of strokes: [InkStroke]) -> BoardRect? {
        var union: BoardRect?
        for stroke in strokes {
            guard let rect = boundingRect(of: stroke) else { continue }
            guard let current = union else {
                union = rect
                continue
            }
            let minX = min(current.minX, rect.minX)
            let minY = min(current.minY, rect.minY)
            union = BoardRect(
                x: minX, y: minY, width: max(current.maxX, rect.maxX) - minX, height: max(current.maxY, rect.maxY) - minY)
        }
        return union
    }

    /// No máximo `limit` pontos escolhidos a intervalos iguais ao longo da lista, sempre com o primeiro e o último: o traço
    /// perde detalhe, mas não perde o fim, como perderia se fosse cortado. Com `limit` menor que 2 só cabe o primeiro ponto.
    public static func downsampled(_ points: [BoardPoint], toAtMost limit: Int) -> [BoardPoint] {
        guard points.count > limit else { return points }
        guard limit >= 2 else { return limit == 1 ? [points[0]] : [] }
        let last = points.count - 1
        var result: [BoardPoint] = []
        result.reserveCapacity(limit)
        for step in 0..<limit {
            // A conta em inteiros dá índices exatos e crescentes, com o último caindo em `last`.
            result.append(points[step * last / (limit - 1)])
        }
        return result
    }
}
