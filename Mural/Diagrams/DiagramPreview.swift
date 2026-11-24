import MuralDiagram
import SwiftUI

extension Diagram {
    /// A caixa que os nós ocupam, em pontos do diagrama, a partir da origem.
    var extent: CGSize {
        CGSize(width: nodes.map { $0.x + $0.width }.max() ?? 0, height: nodes.map { $0.y + $0.height }.max() ?? 0)
    }
}

/// O desenho do diagrama. No mural não tem gestos; no editor, `onSelect`, `onMove` e `onResize` ligam o toque, o arrasto do nó e a
/// alça de tamanho (em pontos do diagrama, já divididos pelo zoom).
struct DiagramPreview: View {
    let diagram: Diagram
    /// Pontos de tela por ponto do diagrama (o zoom do editor). Escala as medidas em vez de usar `scaleEffect`, para os gestos
    /// continuarem em pontos de tela.
    var scale: CGFloat = 1
    var selected: String? = nil
    /// A capa desenha só formas e linhas: texto pequeno demais para ler custa desenho sem informação.
    var showsText = true
    var onSelect: ((String) -> Void)? = nil
    /// Clique no vazio da prévia.
    var onClear: (() -> Void)? = nil
    /// Duplo clique no nó.
    var onEdit: ((String) -> Void)? = nil
    var onMove: ((String, CGSize) -> Void)? = nil
    var onResize: ((String, CGSize) -> Void)? = nil

    /// O nó em arrasto e o deslocamento dele em pontos de tela. Vive só aqui, zerado ao soltar: o modelo recebe UMA gravação
    /// (`onMove`) e, durante o gesto, as setas seguem o nó pelo `Canvas`, sem tocar no diagrama.
    @State private var drag: (id: String, offset: CGSize)?

    /// As pontas de uma seta, em pontos de tela: o centro de cada nó, somado ao deslocamento do nó que está sendo arrastado.
    nonisolated static func endpoints(
        from a: Diagram.Node, to b: Diagram.Node, scale: CGFloat, drag: (id: String, offset: CGSize)?
    ) -> (start: CGPoint, end: CGPoint) {
        func center(_ node: Diagram.Node) -> CGPoint {
            let shift = drag?.id == node.id ? drag!.offset : .zero
            return CGPoint(
                x: (node.x + node.width / 2) * scale + shift.width, y: (node.y + node.height / 2) * scale + shift.height)
        }
        return (center(a), center(b))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let onClear {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: onClear).accessibilityHidden(true)
            }
            Canvas { context, _ in
                // Um dicionário por desenho: procurar o nó de cada aresta na lista custaria nós × arestas.
                let nodesByID = Dictionary(diagram.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for edge in diagram.edges {
                    guard let a = nodesByID[edge.source], let b = nodesByID[edge.target] else { continue }
                    let (start, end) = Self.endpoints(from: a, to: b, scale: scale, drag: drag)
                    var line = Path()
                    line.move(to: start)
                    line.addLine(to: end)
                    context.stroke(line, with: .foreground, lineWidth: 2)
                    let middle = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
                    if edge.arrow {
                        let angle = atan2(end.y - start.y, end.x - start.x)
                        let arm = 10 * scale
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
                DiagramNodeView(
                    node: node, scale: scale, isSelected: selected == node.id, showsText: showsText,
                    dragOffset: drag?.id == node.id ? drag!.offset : .zero,
                    onSelect: onSelect, onEdit: onEdit, onMove: onMove, onResize: onResize,
                    onDrag: { id, offset in
                        // Arrastar também seleciona, ao começar.
                        if drag == nil, offset != nil { onSelect?(id) }
                        drag = offset.map { (id, $0) }
                    })
            }
        }
        // Os gestos do nó medem aqui, num espaço que não anda: o da própria alça andava com o nó que ela faz crescer.
        .coordinateSpace(.named(diagramSpace))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// O espaço dos gestos do editor, o da `ZStack` da prévia (capas e PNG não têm gestos: lá ele não faz nada).
private let diagramSpace = "diagram-preview"

/// Um nó: forma, texto e, no editor, o arrasto e a alça de tamanho que acompanham o ponteiro enquanto o gesto dura.
private struct DiagramNodeView: View {
    let node: Diagram.Node
    let scale: CGFloat
    let isSelected: Bool
    let showsText: Bool
    let dragOffset: CGSize
    let onSelect: ((String) -> Void)?
    let onEdit: ((String) -> Void)?
    let onMove: ((String, CGSize) -> Void)?
    let onResize: ((String, CGSize) -> Void)?
    /// Avisa a prévia do arrasto em curso (`nil` ao soltar), para as setas acompanharem.
    let onDrag: (String, CGSize?) -> Void

    @GestureState private var grow = CGSize.zero

    private var width: CGFloat { max(DiagramEditorModel.minimumSide * scale, node.width * scale + grow.width) }
    private var height: CGFloat { max(DiagramEditorModel.minimumSide * scale, node.height * scale + grow.height) }

    private var font: Font {
        let size = node.fontSize * scale
        return node.fontName.map { .custom($0, size: size) } ?? .system(size: size)
    }

    private var shapeName: String {
        switch node.shape {
        case .rectangle: "Retângulo"
        case .diamond: "Losango"
        case .circle: "Círculo"
        }
    }

    var body: some View {
        Text(showsText ? node.label : "")
            .font(font)
            .foregroundStyle(diagramColor(node.style.color) ?? .primary)
            .frame(width: width, height: height)
            .background {
                DiagramShape(shape: node.shape).fill(diagramColor(node.style.fill) ?? Color(nsColor: .windowBackgroundColor))
            }
            .overlay {
                DiagramShape(shape: node.shape).stroke(
                    isSelected ? Color.accentColor : (diagramColor(node.style.stroke) ?? .primary),
                    lineWidth: isSelected ? 2 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelected, onResize != nil { resizeHandle }
            }
            .offset(x: node.x * scale + dragOffset.width, y: node.y * scale + dragOffset.height)
            .gesture(
                DragGesture(coordinateSpace: .named(diagramSpace))
                    .onChanged { onDrag(node.id, $0.translation) }
                    .onEnded { value in
                        onDrag(node.id, nil)
                        onMove?(node.id, CGSize(width: value.translation.width / scale, height: value.translation.height / scale))
                    },
                isEnabled: onMove != nil
            )
            .gesture(TapGesture().onEnded { onSelect?(node.id) }, isEnabled: onSelect != nil)
            .simultaneousGesture(TapGesture(count: 2).onEnded { onEdit?(node.id) }, isEnabled: onEdit != nil)
            .modifier(
                EditorAccessibility(enabled: onSelect != nil, node: node, shapeName: shapeName, isSelected: isSelected) {
                    onSelect?(node.id)
                })
    }

    private var resizeHandle: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 12, height: 12)
            .padding(4)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .named(diagramSpace))
                    .updating($grow) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        onResize?(node.id, CGSize(width: value.translation.width / scale, height: value.translation.height / scale))
                    }
            )
            .accessibilityHidden(true)
    }
}

/// No editor, cada nó é um elemento de acessibilidade com a forma e o texto no rótulo; no mural, a view de cima já é o elemento.
private struct EditorAccessibility: ViewModifier {
    let enabled: Bool
    let node: Diagram.Node
    let shapeName: String
    let isSelected: Bool
    let select: () -> Void

    func body(content: Content) -> some View {
        if enabled {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(shapeName): \(node.label)")
                .accessibilityIdentifier("diagram-editor-node-\(node.id)")
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction(.default, select)
        } else {
            content
        }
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
    value.flatMap { Color(diagramHex: $0) }
}
