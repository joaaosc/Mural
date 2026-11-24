import MuralDiagram
import Observation
import SwiftUI

/// O estado do editor de diagramas, usado pelo painel da barra lateral e pela folha do diagrama que já está no mural. As
/// operações vivem em `Diagram` (pacote, com testes); aqui só se guardam a seleção e o zoom, e cada mudança passa por essas
/// operações: o diagrama nunca fica inválido.
@Observable
final class DiagramEditorModel {
    /// Menor lado de um nó ao redimensionar, em pontos do diagrama.
    static let minimumSide = 40.0

    private(set) var diagram: Diagram {
        didSet { isValid = diagram.isValid }
    }
    private(set) var isValid: Bool
    var selectedID: String?
    var zoom = 1.0
    /// A área visível da prévia em pontos do diagrama; a view a atualiza ao rolar. Fora da observação: muda a cada quadro.
    @ObservationIgnored var visibleRect = CGRect.zero
    /// Pedidos de foco no campo "Texto" (nó novo, duplo clique): contador, para a view tratar cada um uma vez.
    private(set) var textFocusRequest = 0

    init(diagram: Diagram = Diagram()) {
        self.diagram = diagram
        self.isValid = diagram.isValid
    }

    var selectedNode: Diagram.Node? { selectedID.flatMap { diagram.node(id: $0) } }

    /// O diagrama pronto para ir ao mural: posições a partir da origem (nó com x ou y negativo ficaria fora da área clicável).
    var finalDiagram: Diagram {
        var copy = diagram
        copy.normalizeToOrigin()
        return copy
    }

    // MARK: Nós

    func addNode(_ shape: Diagram.Shape) {
        let title: String
        switch shape {
        case .rectangle: title = "Retângulo"
        case .diamond: title = "Losango"
        case .circle: title = "Círculo"
        }
        // Perto do nó selecionado (logo abaixo dele); sem seleção, no centro da área visível.
        let anchor: (x: Double, y: Double) =
            selectedNode.map { ($0.x, $0.y + $0.height + 40) } ?? (visibleRect.midX - 80, visibleRect.midY - 40)
        if let id = diagram.addNode(shape: shape, label: title, near: anchor) {
            selectedID = id
            textFocusRequest += 1
        }
    }

    /// Duplo clique num nó: seleciona e pede o foco no texto.
    func edit(_ id: String) {
        selectedID = id
        textFocusRequest += 1
    }

    func removeSelectedNode() {
        guard let id = selectedID, diagram.removeNode(id: id) else { return }
        selectedID = nil
    }

    func move(_ id: String, by delta: CGSize) {
        diagram.updateNode(id: id) {
            $0.x += delta.width
            $0.y += delta.height
        }
    }

    func resize(_ id: String, by delta: CGSize) {
        diagram.updateNode(id: id) {
            $0.width = max(Self.minimumSide, $0.width + delta.width)
            $0.height = max(Self.minimumSide, $0.height + delta.height)
        }
    }

    /// Binding por id: lê e escreve o nó que tem esse id agora, e não uma posição da lista guardada de antes.
    func binding<Value>(_ id: String, _ keyPath: WritableKeyPath<Diagram.Node, Value>, default fallback: Value) -> Binding<Value> {
        Binding(
            get: { self.diagram.node(id: id)?[keyPath: keyPath] ?? fallback },
            set: { value in self.diagram.updateNode(id: id) { $0[keyPath: keyPath] = value } })
    }

    // MARK: Conexões

    /// Liga o nó selecionado ao escolhido no menu "Ligar a…".
    func connect(to target: String) {
        guard let source = selectedID else { return }
        diagram.connect(from: source, to: target)
    }

    func removeEdge(at index: Int) { diagram.removeEdge(at: index) }

    func edgeLabelBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { self.diagram.edges.indices.contains(index) ? (self.diagram.edges[index].label ?? "") : "" },
            set: { self.diagram.setLabel($0, onEdgeAt: index) })
    }

    /// Refaz as posições na direção que o diagrama já tem (a do Mermaid de origem, ou de cima para baixo).
    func reorganize() { diagram.reorganize(direction: diagram.direction) }
}

extension Color {
    /// A cor de um nó gravada como `#RRGGBB` (diagramas que já têm cor); `nil` se o texto não é uma cor inteira.
    init?(diagramHex value: String) {
        guard Diagram.isHexColor(value), let rgb = UInt(value.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
