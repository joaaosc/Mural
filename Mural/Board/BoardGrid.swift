import CoreGraphics
import MuralKit

nonisolated enum BoardGrid {
    static let subdivision: CGFloat = 20
    static let majorSpacing: CGFloat = subdivision * 5

    /// A atração é medida na tela e deixa um intervalo livre mesmo com o mural reduzido.
    static func snappedTranslation(_ translation: CGSize, from origin: BoardPoint, zoom: CGFloat) -> CGSize {
        let radius = min(6 / zoom, subdivision / 3)
        func snapped(_ delta: CGFloat, at origin: CGFloat) -> CGFloat {
            let target = origin + delta
            let line = nearestLine(to: target)
            let correction = line - target
            guard abs(correction) <= radius,
                line >= BoardLayout.minimumCoordinate, line <= BoardLayout.maximumCoordinate
            else { return delta }
            return delta + correction
        }
        return CGSize(width: snapped(translation.width, at: origin.x), height: snapped(translation.height, at: origin.y))
    }

    /// O domínio recebe o centro pretendido e procura uma vaga a partir do canto, em passos de 40 pontos.
    static func alignedCreationAnchor(_ anchor: BoardPoint, for kind: ItemKind) -> BoardPoint {
        // O post-it novo nasce maior que o padrão do tipo: o canto dele é que precisa cair na grade.
        let size =
            kind == .sticky
            ? (width: BoardLayout.newStickySize.width, height: BoardLayout.newStickySize.height) : BoardLayout.cardSize(for: kind)
        return BoardPoint(
            x: nearestLine(to: anchor.x - size.width / 2) + size.width / 2,
            y: nearestLine(to: anchor.y - size.height / 2) + size.height / 2)
    }

    private static func nearestLine(to coordinate: CGFloat) -> CGFloat {
        (coordinate / subdivision).rounded() * subdivision
    }
}
