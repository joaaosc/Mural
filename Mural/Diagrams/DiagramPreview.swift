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

    /// O nó em arrasto (mover e crescer) e a variação dele em pontos de tela. `@GestureState` se zera sozinho ao soltar OU ao
    /// cancelar o gesto (folha ou menu que abre, app que perde o foco): o nó nunca fica deslocado sem o modelo ter mudado. O modelo
    /// recebe UMA gravação (`onMove`/`onResize`) e, durante o gesto, as setas seguem o nó pelo `Canvas`, sem tocar no diagrama.
    @GestureState private var drag: (id: String, offset: CGSize)?
    @GestureState private var grow: (id: String, offset: CGSize)?

    /// O tamanho do nó em pontos de tela, com o crescimento em curso e o mínimo (a mesma conta do nó desenhado e das setas).
    nonisolated static func screenSize(of node: Diagram.Node, scale: CGFloat, grow: CGSize) -> CGSize {
        CGSize(
            width: max(DiagramEditorModel.minimumSide * scale, node.width * scale + grow.width),
            height: max(DiagramEditorModel.minimumSide * scale, node.height * scale + grow.height))
    }

    /// As pontas de uma seta, em pontos de tela: o centro de cada nó, somado ao deslocamento do nó que está sendo arrastado e ao
    /// crescimento do que está sendo redimensionado (o canto de cima à esquerda fica parado, então o centro anda metade).
    nonisolated static func endpoints(
        from a: Diagram.Node, to b: Diagram.Node, scale: CGFloat, drag: (id: String, offset: CGSize)?,
        grow: (id: String, offset: CGSize)? = nil
    ) -> (start: CGPoint, end: CGPoint) {
        let scale = max(scale, 0.01)
        func center(_ node: Diagram.Node) -> CGPoint {
            let shift = drag?.id == node.id ? drag?.offset ?? .zero : .zero
            let size = screenSize(of: node, scale: scale, grow: grow?.id == node.id ? grow?.offset ?? .zero : .zero)
            return CGPoint(x: node.x * scale + size.width / 2 + shift.width, y: node.y * scale + size.height / 2 + shift.height)
        }
        return (center(a), center(b))
    }

    var body: some View {
        let scale = max(self.scale, 0.01)
        ZStack(alignment: .topLeading) {
            if let onClear {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: onClear).accessibilityHidden(true)
            }
            Canvas { context, _ in
                // Um dicionário por desenho: procurar o nó de cada aresta na lista custaria nós × arestas.
                let nodesByID = Dictionary(diagram.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                for edge in diagram.edges {
                    guard let a = nodesByID[edge.source], let b = nodesByID[edge.target] else { continue }
                    let (start, end) = Self.endpoints(from: a, to: b, scale: scale, drag: drag, grow: grow)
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
                    dragOffset: drag?.id == node.id ? drag?.offset ?? .zero : .zero,
                    growOffset: grow?.id == node.id ? grow?.offset ?? .zero : .zero,
                    drag: $drag, grow: $grow,
                    onSelect: onSelect, onEdit: onEdit, onMove: onMove, onResize: onResize
                )
                // Só os dados decidem refazer o nó (os fechos não mudam de efeito): no arrasto, só o nó arrastado reavalia.
                .equatable()
            }
        }
        // Os gestos do nó medem aqui, num espaço que não anda: o da própria alça andava com o nó que ela faz crescer.
        .coordinateSpace(.named(diagramSpace))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// O espaço dos gestos do editor, o da `ZStack` da prévia (capas e PNG não têm gestos: lá ele não faz nada).
private let diagramSpace = "diagram-preview"

/// Tudo o que muda o desenho de um nó. Fora daqui só há fechos e estados de gesto, que não mudam o que o nó mostra.
struct DiagramNodeInput: Equatable {
    let node: Diagram.Node
    let scale: CGFloat
    let isSelected: Bool
    let showsText: Bool
    let dragOffset: CGSize
    let growOffset: CGSize
}

/// Um nó: forma, texto e, no editor, o arrasto e a alça de tamanho que acompanham o ponteiro enquanto o gesto dura.
private struct DiagramNodeView: View, Equatable {
    static func == (a: Self, b: Self) -> Bool { a.input == b.input }

    private var input: DiagramNodeInput {
        DiagramNodeInput(
            node: node, scale: scale, isSelected: isSelected, showsText: showsText, dragOffset: dragOffset, growOffset: growOffset)
    }

    let node: Diagram.Node
    let scale: CGFloat
    let isSelected: Bool
    let showsText: Bool
    let dragOffset: CGSize
    let growOffset: CGSize
    /// Os estados de gesto moram na prévia (as setas leem); o nó só os alimenta.
    let drag: GestureState<(id: String, offset: CGSize)?>
    let grow: GestureState<(id: String, offset: CGSize)?>
    let onSelect: ((String) -> Void)?
    let onEdit: ((String) -> Void)?
    let onMove: ((String, CGSize) -> Void)?
    let onResize: ((String, CGSize) -> Void)?

    private var size: CGSize { DiagramPreview.screenSize(of: node, scale: scale, grow: growOffset) }

    private var font: Font {
        let size = node.fontSize * scale
        return node.fontName.map { .custom($0, size: size) } ?? .system(size: size)
    }

    private var shapeName: String { node.shape.title }

    var body: some View {
        Text(showsText ? node.label : "")
            .font(font)
            .foregroundStyle(diagramColor(node.style.color) ?? .primary)
            .frame(width: size.width, height: size.height)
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
                    .updating(drag) { value, state, _ in state = (node.id, value.translation) }
                    // Arrastar também seleciona, ao começar.
                    .onChanged { _ in if !isSelected { onSelect?(node.id) } }
                    .onEnded { value in
                        let safeScale = max(scale, 0.01)
                        onMove?(node.id, CGSize(width: value.translation.width / safeScale, height: value.translation.height / safeScale))
                    },
                isEnabled: onMove != nil
            )
            .gesture(TapGesture().onEnded { onSelect?(node.id) }, isEnabled: onSelect != nil)
            .simultaneousGesture(TapGesture(count: 2).onEnded { onEdit?(node.id) }, isEnabled: onEdit != nil)
            .modifier(
                EditorAccessibility(
                    enabled: onSelect != nil, node: node, shapeName: shapeName, isSelected: isSelected,
                    select: { onSelect?(node.id) }, onMove: onMove, onResize: onResize))
    }

    private var resizeHandle: some View {
        Circle()
            .fill(Color.accentColor)
            .frame(width: 12, height: 12)
            .padding(4)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .named(diagramSpace))
                    .updating(grow) { value, state, _ in state = (node.id, value.translation) }
                    .onEnded { value in
                        let safeScale = max(scale, 0.01)
                        onResize?(node.id, CGSize(width: value.translation.width / safeScale, height: value.translation.height / safeScale))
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
    let onMove: ((String, CGSize) -> Void)?
    let onResize: ((String, CGSize) -> Void)?

    // Uma gravação por ação; os passos são em pontos do diagrama.
    private func move(_ dx: Double, _ dy: Double) { onMove?(node.id, CGSize(width: dx, height: dy)) }
    private func grow(_ step: Double) { onResize?(node.id, CGSize(width: step, height: step)) }

    func body(content: Content) -> some View {
        if enabled {
            content
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(shapeName): \(node.label)")
                .accessibilityIdentifier("diagram-editor-node-\(node.id)")
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction(.default, select)
                .accessibilityAction(named: "Mover para cima") { move(0, -DiagramEditorModel.keyboardStep) }
                .accessibilityAction(named: "Mover para baixo") { move(0, DiagramEditorModel.keyboardStep) }
                .accessibilityAction(named: "Mover para a esquerda") { move(-DiagramEditorModel.keyboardStep, 0) }
                .accessibilityAction(named: "Mover para a direita") { move(DiagramEditorModel.keyboardStep, 0) }
                .accessibilityAction(named: "Aumentar") { grow(DiagramEditorModel.keyboardStep) }
                .accessibilityAction(named: "Diminuir") { grow(-DiagramEditorModel.keyboardStep) }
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
