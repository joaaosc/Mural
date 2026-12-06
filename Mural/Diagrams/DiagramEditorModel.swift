import MuralDiagram
import Observation
import SwiftUI

/// O estado do editor de diagramas, usado pelo painel da barra lateral e pela folha do diagrama que já está no mural. As
/// operações vivem em `Diagram` (pacote, com testes); aqui só se guardam a seleção e o zoom, e cada mudança passa por essas
/// operações: o diagrama nunca fica inválido.
@Observable
final class DiagramEditorModel {
    /// Menor lado de um nó ao redimensionar, em pontos do diagrama.
    nonisolated static let minimumSide = 40.0
    /// Passo, em pontos do diagrama, das ações de teclado e de acessibilidade (mover e redimensionar um nó).
    nonisolated static let keyboardStep = 20.0

    /// Uma conexão como a lista do editor a mostra. O id nasce do par ligado (não do índice), para a linha, o foco e o texto em
    /// edição não passarem para a vizinha quando uma conexão some.
    struct EdgeRow: Equatable, Identifiable {
        let id: String
        let index: Int
        let sourceID: String
        let targetID: String
        let sourceName: String
        let targetName: String
        let label: String
    }

    struct NodeLabel: Equatable, Identifiable {
        let id: String
        let label: String
    }

    /// As operações do pacote só devolvem diagramas válidos (`updateNode` recusa o que não for); por isso a validade NÃO é
    /// refeita a cada mudança, e sim só depois das operações que não se validam sozinhas (`revalidate`).
    private(set) var diagram: Diagram {
        didSet {
            // Qualquer outra edição depois de uma ação desfazível encerra a volta atrás: restaurar jogaria a edição fora.
            if !keepsSnapshot, undoSnapshot != nil { undoSnapshot = nil }
            refreshDerived()
        }
    }
    /// O diagrama de antes da última ação desfazível (reorganizar, remover nó, desligar conexão; um nível só) e o nome dela.
    private(set) var undoSnapshot: Diagram?
    /// O título do botão de desfazer (frase inteira), do último passo desfazível.
    private(set) var undoTitle = ""
    @ObservationIgnored private var keepsSnapshot = false
    var canUndo: Bool { undoSnapshot != nil }
    private(set) var isValid: Bool
    /// Valores derivados do diagrama, guardados e só gravados quando mudam: as views-folha leem estes e não `diagram`, e assim
    /// digitar o texto de um nó não refaz a lista de conexões nem o resto do editor.
    private(set) var edgeRows: [EdgeRow] = []
    private(set) var nodeLabels: [NodeLabel] = []
    private(set) var hasNodes = false
    private(set) var hasSelectedNode = false
    /// Quantas vezes o diagrama inteiro foi validado pelo modelo (os testes vigiam: digitar não valida de novo).
    @ObservationIgnored private(set) var validationCount = 0
    var selectedID: String? {
        didSet { if selectedID != oldValue { refreshDerived() } }
    }
    var zoom = 1.0
    /// A área visível da prévia em pontos do diagrama; a view a atualiza ao rolar. Fora da observação: muda a cada quadro.
    @ObservationIgnored var visibleRect = CGRect.zero
    @ObservationIgnored var textFocusHandled = 0
    /// Pedidos de foco no campo "Texto" (nó novo, duplo clique): contador, para a view tratar cada um uma vez.
    private(set) var textFocusRequest = 0

    init(diagram: Diagram = Diagram()) {
        self.diagram = diagram
        self.isValid = diagram.isValid
        refreshDerived()
    }

    private func revalidate() {
        validationCount += 1
        isValid = diagram.isValid
    }

    private func refreshDerived() {
        let rows = makeEdgeRows()
        if rows != edgeRows { edgeRows = rows }
        let labels = diagram.nodes.map { NodeLabel(id: $0.id, label: $0.label) }
        if labels != nodeLabels { nodeLabels = labels }
        let nodes = !diagram.nodes.isEmpty
        if nodes != hasNodes { hasNodes = nodes }
        let selected = selectedNode != nil
        if selected != hasSelectedNode { hasSelectedNode = selected }
    }

    private func makeEdgeRows() -> [EdgeRow] {
        var seen: [String: Int] = [:]
        var names: [String: String] = [:]
        for node in diagram.nodes { names[node.id] = node.label }
        return diagram.edges.enumerated().map { index, edge in
            let pair = "\(edge.source)>\(edge.target)"
            let occurrence = seen[pair, default: 0]
            seen[pair] = occurrence + 1
            return EdgeRow(
                id: occurrence == 0 ? pair : "\(pair)#\(occurrence)", index: index, sourceID: edge.source, targetID: edge.target,
                sourceName: names[edge.source] ?? edge.source, targetName: names[edge.target] ?? edge.target,
                label: edge.label ?? "")
        }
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
        let base = shape.title
        // Nomes iguais ficam indistinguíveis no menu "Ligar a…" e na lista de conexões: o repetido ganha número.
        var title = base
        var number = 2
        while diagram.nodes.contains(where: { $0.label == title }) {
            title = String(
                localized: "\(base) \(number)", comment: "Texto de um nó novo que repete um nome: a forma e um número, como Retângulo 2")
            number += 1
        }
        // Ao lado do nó selecionado; sem seleção, no centro da área visível; diagrama vazio, na grade a partir da origem.
        let anchor: (x: Double, y: Double)? =
            selectedNode.map { ($0.x + $0.width + 40, $0.y) }
            ?? (diagram.nodes.isEmpty ? nil : (visibleRect.midX - 80, visibleRect.midY - 40))
        if let id = diagram.addNode(shape: shape, label: title, near: anchor) {
            selectedID = id
            textFocusRequest += 1
        }
        revalidate()
    }

    /// Duplo clique num nó: seleciona e pede o foco no texto.
    func edit(_ id: String) {
        selectedID = id
        textFocusRequest += 1
    }

    func removeSelectedNode() {
        guard let id = selectedID else { return }
        let removed = undoable(String(localized: "Desfazer remoção do nó", comment: "Botão do editor de diagramas")) {
            diagram.removeNode(id: id)
        }
        guard removed else { return }
        selectedID = nil
        revalidate()
    }

    /// Troca o nó marcado pelo seguinte (ou anterior) da lista, com volta ao começo; sem marcado, o primeiro (ou o último).
    func selectNeighbor(_ step: Int) {
        guard !diagram.nodes.isEmpty else { return }
        let count = diagram.nodes.count
        let current = selectedID.flatMap { id in diagram.nodes.firstIndex { $0.id == id } }
        let next = current.map { ($0 + step + count) % count } ?? (step > 0 ? 0 : count - 1)
        selectedID = diagram.nodes[next].id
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
        revalidate()
    }

    /// A conexão que tem esse id de linha agora (nunca um índice guardado de antes).
    private func index(ofEdge rowID: String) -> Int? { edgeRows.first { $0.id == rowID }?.index }

    func removeEdge(_ rowID: String) {
        guard let index = index(ofEdge: rowID) else { return }
        undoable(String(localized: "Desfazer desligar conexão", comment: "Botão do editor de diagramas")) { diagram.removeEdge(at: index) }
        revalidate()
    }

    func edgeLabelBinding(_ rowID: String) -> Binding<String> {
        Binding(
            get: { self.edgeRows.first { $0.id == rowID }?.label ?? "" },
            set: { value in
                if let index = self.index(ofEdge: rowID) { self.diagram.setLabel(value, onEdgeAt: index) }
            })
    }

    /// Refaz as posições na direção que o diagrama já tem (a do Mermaid de origem, ou de cima para baixo).
    func reorganize() {
        undoable(String(localized: "Desfazer reorganização", comment: "Botão do editor de diagramas")) {
            diagram.reorganize(direction: diagram.direction)
        }
        revalidate()
    }

    /// Roda a mudança guardando o diagrama de antes para o "Desfazer". Se nada mudou (reorganizar de novo dá o mesmo arranjo),
    /// o instantâneo anterior fica, em vez de ser trocado por um estado igual ao atual.
    @discardableResult
    private func undoable<Result>(_ title: String, _ change: () -> Result) -> Result {
        let before = diagram
        keepsSnapshot = true
        let result = change()
        keepsSnapshot = false
        if diagram != before {
            undoSnapshot = before
            undoTitle = title
        }
        return result
    }

    /// Zera o rascunho do painel (o "Novo Diagrama"); entra no desfazer, então não pede confirmação.
    func startOver() {
        guard hasNodes else { return }
        undoable(String(localized: "Desfazer novo diagrama", comment: "Botão do editor de diagramas")) { diagram = Diagram() }
        selectedID = nil
        revalidate()
    }

    func undo() {
        guard let before = undoSnapshot else { return }
        keepsSnapshot = true
        diagram = before
        keepsSnapshot = false
        undoSnapshot = nil
        // O nó marcado pode ter deixado de existir (ou voltado): a seleção só fica se o nó está lá.
        if selectedID != nil, selectedNode == nil { selectedID = nil }
        revalidate()
    }
}

extension Diagram.Shape {
    /// O nome da forma, no botão, na lista e na fala do nó. Também é o texto de um nó novo, que a pessoa pode trocar.
    var title: String {
        switch self {
        case .rectangle: String(localized: "Retângulo", comment: "Forma de um nó do diagrama")
        case .diamond: String(localized: "Losango", comment: "Forma de um nó do diagrama")
        case .circle: String(localized: "Círculo", comment: "Forma de um nó do diagrama")
        }
    }
}

extension Color {
    /// A cor de um nó gravada como `#RRGGBB` (diagramas que já têm cor); `nil` se o texto não é uma cor inteira.
    init?(diagramHex value: String) {
        guard Diagram.isHexColor(value), let rgb = UInt(value.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}
