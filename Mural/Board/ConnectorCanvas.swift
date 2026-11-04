import MuralKit
import SwiftUI

/// As linhas das ligações à vista, desenhadas de uma vez. Comparável pelas linhas, pela marcada, pela região, pelo zoom e pela
/// aparência: um quadro de rolagem ou um arrasto de cartão sem ligação não redesenham nada.
///
/// O `Canvas` tem o tamanho de `rect` em pontos da tela (`inkScreenResolution`), nunca do mural inteiro: com o mural reduzido, uma
/// imagem em pontos do mural ficaria várias vezes maior que a janela.
struct ConnectorCanvas: View, Equatable {
    let lines: [ConnectorGeometry.Line]
    let selectedID: UUID?
    /// A parte do mural que o `Canvas` cobre, em pontos do mural.
    let rect: CGRect
    let zoom: CGFloat
    let colorScheme: ColorScheme

    /// A espessura da linha, em pontos do mural.
    static let lineWidth: CGFloat = 2
    /// A da ligação marcada, mais grossa para se destacar também sem cor.
    static let selectedLineWidth: CGFloat = 3.5

    var body: some View {
        let lines = lines
        let selectedID = selectedID
        let rect = rect
        let zoom = zoom
        let colorScheme = colorScheme
        Canvas { context, _ in
            context.scaleBy(x: zoom, y: zoom)
            context.translateBy(x: -rect.minX, y: -rect.minY)
            // A marcada por último, por cima das que cruzam com ela.
            for line in lines where line.id != selectedID {
                Self.draw(line, isSelected: false, colorScheme: colorScheme, in: context)
            }
            if let selected = lines.first(where: { $0.id == selectedID }) {
                Self.draw(selected, isSelected: true, colorScheme: colorScheme, in: context)
            }
        }
        .inkScreenResolution(size: rect.size, zoom: zoom)
        .offset(x: rect.minX, y: rect.minY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// O traço e as pontas de seta de uma ligação. O traço para na base de cada seta (`ConnectorGeometry.shaft`) e tem a ponta reta:
    /// a cor padrão é translúcida, e o traço por baixo da seta escureceria o encontro dos dois.
    private static func draw(
        _ line: ConnectorGeometry.Line, isSelected: Bool, colorScheme: ColorScheme, in context: GraphicsContext
    ) {
        let color = isSelected ? Color.accentColor : line.connector.color.map { InkStyle.color($0, in: colorScheme) } ?? .secondary
        let shaft = ConnectorGeometry.shaft(for: line.segment, head: line.connector.head)
        var path = Path()
        path.move(to: shaft.start)
        path.addLine(to: shaft.end)
        context.stroke(
            path, with: .color(color),
            style: StrokeStyle(lineWidth: isSelected ? selectedLineWidth : lineWidth, lineCap: .butt))
        for triangle in ConnectorGeometry.arrowheads(for: line.segment, head: line.connector.head) {
            var head = Path()
            head.addLines(triangle)
            head.closeSubpath()
            context.fill(head, with: .color(color))
        }
    }
}
