import Foundation

public struct Diagram: Codable, Equatable, Sendable {
    public enum Direction: String, Codable, Sendable {
        case tb = "TB"
        case bt = "BT"
        case lr = "LR"
        case rl = "RL"
    }
    public enum Shape: String, Codable, Sendable { case rectangle, diamond, circle }
    public struct Style: Codable, Equatable, Sendable {
        public var fill: String?
        public var stroke: String?
        public var color: String?
        public init(fill: String? = nil, stroke: String? = nil, color: String? = nil) {
            self.fill = fill
            self.stroke = stroke
            self.color = color
        }
    }
    public struct Node: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        public var label: String
        public var shape: Shape
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double
        public var fontName: String?
        public var fontSize: Double
        public var style: Style
        public init(
            id: String, label: String, shape: Shape = .rectangle, x: Double = 0, y: Double = 0,
            width: Double = 160, height: Double = 80, fontName: String? = nil,
            fontSize: Double = 14, style: Style = .init()
        ) {
            self.id = id
            self.label = label
            self.shape = shape
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.fontName = fontName
            self.fontSize = fontSize
            self.style = style
        }
    }
    public struct Edge: Codable, Equatable, Sendable {
        public var source: String
        public var target: String
        public var label: String?
        public var arrow: Bool
        public init(source: String, target: String, label: String? = nil, arrow: Bool = true) {
            self.source = source
            self.target = target
            self.label = label
            self.arrow = arrow
        }
    }
    public var direction: Direction
    public var nodes: [Node]
    public var edges: [Edge]
    public init(direction: Direction = .tb, nodes: [Node] = [], edges: [Edge] = []) {
        self.direction = direction
        self.nodes = nodes
        self.edges = edges
    }
    /// Tetos aplicados na criação, na leitura do arquivo e na chegada da sincronização (`isValid`). Comparações com NaN são
    /// falsas, então os `<=` já recusam NaN e infinitos.
    enum Limits {
        static let coordinate = 1_000_000.0
        static let dimension = 10_000.0
        static let fontSize = 512.0
        static let maximumNodes = 1_000
        static let maximumEdges = 3_000
    }

    public var isValid: Bool {
        guard nodes.count <= Limits.maximumNodes, edges.count <= Limits.maximumEdges else { return false }
        var ids = Set<String>()
        for node in nodes {
            guard !node.id.isEmpty, node.id.utf8.count <= 256, ids.insert(node.id).inserted,
                node.label.utf8.count <= 4_096, abs(node.x) <= Limits.coordinate, abs(node.y) <= Limits.coordinate,
                node.width > 0, node.width <= Limits.dimension, node.height > 0, node.height <= Limits.dimension,
                node.fontSize > 0, node.fontSize <= Limits.fontSize, (node.fontName?.utf8.count ?? 0) <= 256,
                [node.style.fill, node.style.stroke, node.style.color].allSatisfy({ ($0?.utf8.count ?? 0) <= 256 })
            else { return false }
        }
        return edges.allSatisfy { ids.contains($0.source) && ids.contains($0.target) && ($0.label?.utf8.count ?? 0) <= 4_096 }
    }

}

public struct MermaidError: Error, Equatable, Sendable, LocalizedError {
    public let line: Int
    public let column: Int
    public let message: String
    public init(line: Int, column: Int, message: String) {
        self.line = line
        self.column = column
        self.message = message
    }
    public var errorDescription: String? {
        String(
            localized: "Linha \(String(line)), coluna \(String(column)): \(message).", bundle: #bundle,
            comment:
                "Erro ao ler um diagrama em Mermaid. Os valores são a linha, a coluna e a descrição do problema (uma frase curta, sem ponto final, já traduzida)."
        )
    }
}
