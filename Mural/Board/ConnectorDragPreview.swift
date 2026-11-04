import SwiftUI

/// A prévia do arrasto da ferramenta de ligar: a linha tracejada saindo da borda do cartão de origem até o ponteiro (ou até a
/// borda do cartão sob ele, já como a ligação vai ficar) e o realce desse cartão. Em pontos do mural, dentro do zoom do canvas.
///
/// Cada forma tem o quadro do que desenha, e não o do mural inteiro: uma forma do tamanho do mural, com zoom baixo, pediria uma
/// imagem enorme.
struct ConnectorDragPreview: View {
    let start: CGRect
    let candidate: CGRect?
    let pointer: CGPoint
    let zoom: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let candidate {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(.tint, lineWidth: 3 / zoom)
                    .frame(width: candidate.width + 6, height: candidate.height + 6)
                    .offset(x: candidate.minX - 3, y: candidate.minY - 3)
            }
            if let segment = ConnectorGeometry.segment(
                from: start, to: candidate ?? CGRect(origin: pointer, size: .zero))
            {
                let bounds = segment.bounds.insetBy(dx: -2, dy: -2)
                Path { path in
                    path.move(to: CGPoint(x: segment.start.x - bounds.minX, y: segment.start.y - bounds.minY))
                    path.addLine(to: CGPoint(x: segment.end.x - bounds.minX, y: segment.end.y - bounds.minY))
                }
                .stroke(.tint, style: StrokeStyle(lineWidth: ConnectorCanvas.lineWidth, lineCap: .round, dash: [6, 4]))
                .frame(width: bounds.width, height: bounds.height)
                .offset(x: bounds.minX, y: bounds.minY)
            }
        }
        .allowsHitTesting(false)
    }
}
