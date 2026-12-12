import Foundation

/// Operações do editor sobre o diagrama, como funções puras: o editor da interface só as chama. Todas procuram o nó pelo id no
/// momento da chamada (nunca por um índice guardado) e nunca deixam o diagrama inválido.
extension Diagram {
    /// Recuo entre nós ao procurar um lugar livre.
    private static let gap = 40.0

    public func node(id: String) -> Node? { nodes.first { $0.id == id } }

    /// Acrescenta um nó no lugar livre mais perto de `anchor` (ou, sem ele, no primeiro de uma grade) e devolve o id novo; `nil`
    /// se o teto de nós foi atingido.
    @discardableResult
    public mutating func addNode(shape: Shape, label: String, near anchor: (x: Double, y: Double)? = nil) -> String? {
        guard nodes.count < Limits.maximumNodes, label.utf8.count <= 4_096, isValid else { return nil }
        var number = nodes.count + 1
        while nodes.contains(where: { $0.id == "n\(number)" }) { number += 1 }
        var node = Node(id: "n\(number)", label: label, shape: shape)
        let spot = freeSpot(width: node.width, height: node.height, near: anchor)
        node.x = spot.x
        node.y = spot.y
        var candidate = self
        candidate.nodes.append(node)
        guard candidate.isValid else { return nil }
        self = candidate
        return node.id
    }

    /// Tira o nó e as conexões que tocam nele.
    @discardableResult
    public mutating func removeNode(id: String) -> Bool {
        guard let index = nodes.firstIndex(where: { $0.id == id }) else { return false }
        nodes.remove(at: index)
        edges.removeAll { $0.source == id || $0.target == id }
        return true
    }

    /// Altera um nó pelo id; a mudança só vale se o diagrama continua válido.
    @discardableResult
    public mutating func updateNode(id: String, _ change: (inout Node) -> Void) -> Bool {
        guard let index = nodes.firstIndex(where: { $0.id == id }) else { return false }
        var candidate = self
        change(&candidate.nodes[index])
        guard candidate.isValid else { return false }
        self = candidate
        return true
    }

    /// Liga dois nós diferentes. Recusa o par repetido no mesmo sentido e o teto de conexões.
    @discardableResult
    public mutating func connect(from source: String, to target: String) -> Bool {
        guard source != target, node(id: source) != nil, node(id: target) != nil, edges.count < Limits.maximumEdges,
            !edges.contains(where: { $0.source == source && $0.target == target })
        else { return false }
        edges.append(Edge(source: source, target: target))
        return true
    }

    @discardableResult
    public mutating func removeEdge(at index: Int) -> Bool {
        guard edges.indices.contains(index) else { return false }
        edges.remove(at: index)
        return true
    }

    /// Texto vazio tira o rótulo da conexão.
    @discardableResult
    public mutating func setLabel(_ label: String, onEdgeAt index: Int) -> Bool {
        guard edges.indices.contains(index), label.utf8.count <= 4_096 else { return false }
        edges[index].label = label.isEmpty ? nil : label
        return true
    }

    /// `#RRGGBB` (maiúsculas ou minúsculas), ou `nil` para tirar a cor. O modelo nunca guarda valor parcial.
    public static func isHexColor(_ value: String) -> Bool {
        value.utf8.count == 7 && value.first == "#" && value.dropFirst().allSatisfy(\.isHexDigit)
    }

    /// Muda a direção e refaz as posições (o conversor deixa tudo longe da origem negativa).
    public mutating func reorganize(direction: Direction) {
        var candidate = self
        candidate.direction = direction
        Mermaid.layout(&candidate)
        if candidate.isValid { self = candidate }
    }

    /// Desloca tudo para que o menor x e o menor y sejam zero: o quadro do grupo assume origem (0, 0).
    public mutating func normalizeToOrigin() {
        let minX = nodes.map(\.x).min() ?? 0
        let minY = nodes.map(\.y).min() ?? 0
        guard minX != 0 || minY != 0 else { return }
        var candidate = self
        for index in candidate.nodes.indices {
            candidate.nodes[index].x -= minX
            candidate.nodes[index].y -= minY
        }
        if candidate.isValid { self = candidate }
    }

    /// Posições, tamanhos e fontes multiplicados; a fonte acompanha o menor dos dois fatores para o texto continuar cabendo.
    /// Fatores abaixo de 0,2 são limitados. Devolve `self` se o resultado ficaria fora dos tetos.
    public func scaled(x: Double, y: Double) -> Diagram {
        let sx = max(0.2, x)
        let sy = max(0.2, y)
        var copy = self
        for index in copy.nodes.indices {
            copy.nodes[index].x *= sx
            copy.nodes[index].y *= sy
            copy.nodes[index].width *= sx
            copy.nodes[index].height *= sy
            copy.nodes[index].fontSize = min(max(copy.nodes[index].fontSize * min(sx, sy), 6), Limits.fontSize)
        }
        return copy.isValid ? copy : self
    }

    /// O fator único da alça do canto, como numa imagem: o arrasto projetado na diagonal do quadro mostrado (`width` × `height`,
    /// a partir da origem), para o canto andar com o ponteiro. Piso 0,2, o mesmo de `scaled`; quadro sem área não escala.
    public static func cornerScale(dragX: Double, dragY: Double, width: Double, height: Double) -> Double {
        let diagonal = width * width + height * height
        guard diagonal > 0 else { return 1 }
        return max(0.2, 1 + (dragX * width + dragY * height) / diagonal)
    }

    /// Com `anchor` (canto de cima à esquerda desejado), o lugar livre mais perto dele, preferindo o de baixo no empate; sem ele,
    /// o primeiro lugar de uma grade de varredura (por linhas) em que um nó `width` × `height` não encosta em nenhum outro.
    public func freeSpot(width: Double, height: Double, near anchor: (x: Double, y: Double)? = nil) -> (x: Double, y: Double) {
        func isFree(_ x: Double, _ y: Double) -> Bool {
            !nodes.contains { x < $0.x + $0.width && $0.x < x + width && y < $0.y + $0.height && $0.y < y + height }
        }
        if let anchor, anchor.x.isFinite, anchor.y.isFinite, abs(anchor.x) < Limits.coordinate, abs(anchor.y) < Limits.coordinate {
            let stepX = (width + Self.gap) / 2
            let stepY = (height + Self.gap) / 2
            let offsets = (-12...12).flatMap { row in (-12...12).map { (dx: Double($0) * stepX, dy: Double(row) * stepY) } }
            let best = offsets.sorted { lhs, rhs in
                let l = lhs.dx * lhs.dx + lhs.dy * lhs.dy
                let r = rhs.dx * rhs.dx + rhs.dy * rhs.dy
                return l != r ? l < r : lhs.dy > rhs.dy
            }.first {
                // Perto do teto o candidato pode sair do limite e deixar o diagrama inválido.
                abs(anchor.x + $0.dx) <= Limits.coordinate && abs(anchor.y + $0.dy) <= Limits.coordinate
                    && isFree(anchor.x + $0.dx, anchor.y + $0.dy)
            }
            if let best { return (anchor.x + best.dx, anchor.y + best.dy) }
        }
        for row in 0..<200 {
            for column in 0..<20 {
                let x = Double(column) * (width + Self.gap)
                let y = Double(row) * (height + Self.gap)
                if isFree(x, y) { return (x, y) }
            }
        }
        return (0, 0)
    }
}
