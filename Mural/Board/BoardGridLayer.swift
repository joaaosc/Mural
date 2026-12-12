import SwiftUI

struct BoardGridLayer: View, Equatable {
    let viewport: CGRect
    let zoom: CGFloat

    var body: some View {
        if !viewport.isEmpty {
            // A folga cobre a histerese do recorte sem criar uma imagem do tamanho do mural.
            let rect = viewport.insetBy(dx: -viewport.width / 3, dy: -viewport.height / 3)
            let zoom = zoom
            Canvas { context, _ in
                var subdivisions = Path()
                var majors = Path()
                for x in Self.lines(from: rect.minX, through: rect.maxX) {
                    let offset = (x - rect.minX) * zoom
                    let points = [CGPoint(x: offset, y: 0), CGPoint(x: offset, y: rect.height * zoom)]
                    if x.truncatingRemainder(dividingBy: BoardGrid.majorSpacing) == 0 {
                        majors.addLines(points)
                    } else {
                        subdivisions.addLines(points)
                    }
                }
                for y in Self.lines(from: rect.minY, through: rect.maxY) {
                    let offset = (y - rect.minY) * zoom
                    let points = [CGPoint(x: 0, y: offset), CGPoint(x: rect.width * zoom, y: offset)]
                    if y.truncatingRemainder(dividingBy: BoardGrid.majorSpacing) == 0 {
                        majors.addLines(points)
                    } else {
                        subdivisions.addLines(points)
                    }
                }
                context.stroke(subdivisions, with: .color(.primary.opacity(0.09)), lineWidth: 0.5)
                context.stroke(majors, with: .color(.primary.opacity(0.11)), lineWidth: 1)
            }
            .inkScreenResolution(size: rect.size, zoom: zoom)
            .offset(x: rect.minX, y: rect.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private static func lines(from min: CGFloat, through max: CGFloat) -> StrideThrough<CGFloat> {
        let step = BoardGrid.subdivision
        return stride(from: (min / step).rounded(.up) * step, through: max, by: step)
    }
}
