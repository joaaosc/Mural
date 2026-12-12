import MuralKit
import SwiftUI

extension Diagram {
    /// A caixa que os nós ocupam, em pontos do diagrama, a partir da origem.
    var extent: CGSize {
        CGSize(width: nodes.map { $0.x + $0.width }.max() ?? 0, height: nodes.map { $0.y + $0.height }.max() ?? 0)
    }
}

/// Desenho dos diagramas existentes no mural, na capa e na exportação.
struct DiagramPreview: View {
    let diagram: Diagram
    /// A capa desenha só formas e linhas: texto pequeno demais para ler custa desenho sem informação.
    var showsText = true

    nonisolated static func nodeSize(_ node: Diagram.Node) -> CGSize {
        // Mantém o mínimo utilizado pelas versões que criavam os diagramas.
        CGSize(width: max(40, node.width), height: max(40, node.height))
    }

    nonisolated static func endpoints(from a: Diagram.Node, to b: Diagram.Node) -> (start: CGPoint, end: CGPoint) {
        func center(_ node: Diagram.Node) -> CGPoint {
            let size = nodeSize(node)
            return CGPoint(x: node.x + size.width / 2, y: node.y + size.height / 2)
        }
        return (center(a), center(b))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                // Um dicionário por desenho: procurar o nó de cada aresta na lista custaria nós × arestas.
                let nodesByID = Dictionary(diagram.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for edge in diagram.edges {
                    guard let a = nodesByID[edge.source], let b = nodesByID[edge.target] else { continue }
                    let (start, end) = Self.endpoints(from: a, to: b)
                    var line = Path()
                    line.move(to: start)
                    line.addLine(to: end)
                    context.stroke(line, with: .foreground, lineWidth: 2)
                    let middle = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
                    if edge.arrow {
                        let angle = atan2(end.y - start.y, end.x - start.x)
                        let arm: CGFloat = 10
                        var arrow = Path()
                        arrow.move(to: CGPoint(x: middle.x - arm * cos(angle - 0.5), y: middle.y - arm * sin(angle - 0.5)))
                        arrow.addLine(to: middle)
                        arrow.addLine(to: CGPoint(x: middle.x - arm * cos(angle + 0.5), y: middle.y - arm * sin(angle + 0.5)))
                        context.stroke(arrow, with: .foreground, lineWidth: 2)
                    }
                    if showsText, let label = edge.label, !label.isEmpty {
                        context.draw(Text(label).font(.caption), at: CGPoint(x: middle.x, y: middle.y - 12))
                    }
                }
            }.allowsHitTesting(false)
            ForEach(diagram.nodes) { node in
                DiagramNodeView(node: node, showsText: showsText).equatable()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct DiagramNodeView: View, Equatable {
    let node: Diagram.Node
    let showsText: Bool

    private var font: Font {
        node.fontName.map { .custom($0, size: node.fontSize) } ?? .system(size: node.fontSize)
    }

    var body: some View {
        let size = DiagramPreview.nodeSize(node)
        Text(showsText ? node.label : "")
            .font(font)
            .foregroundStyle(diagramColor(node.style.color) ?? .primary)
            .frame(width: size.width, height: size.height)
            .background {
                DiagramShape(shape: node.shape).fill(diagramColor(node.style.fill) ?? Color(nsColor: .windowBackgroundColor))
            }
            .overlay {
                DiagramShape(shape: node.shape).stroke(diagramColor(node.style.stroke) ?? .primary, lineWidth: 1)
            }
            .offset(x: node.x, y: node.y)
    }
}

nonisolated struct DiagramShape: Shape {
    let shape: Diagram.Shape
    func path(in rect: CGRect) -> Path {
        switch shape {
        case .rectangle: Path(roundedRect: rect, cornerRadius: 4)
        case .circle: Path(ellipseIn: rect)
        case .diamond:
            Path { path in
                path.move(to: CGPoint(x: rect.midX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
                path.closeSubpath()
            }
        }
    }
}

private func diagramColor(_ value: String?) -> Color? {
    guard let value, value.utf8.count == 7, value.first == "#",
        value.dropFirst().allSatisfy(\.isHexDigit), let rgb = UInt(value.dropFirst(), radix: 16)
    else { return nil }
    return Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
}
