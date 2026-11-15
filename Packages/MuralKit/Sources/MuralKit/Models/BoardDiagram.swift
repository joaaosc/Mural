import Foundation
import MuralDiagram

public struct BoardDiagram: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var position: BoardPoint
    public var createdAt: Date
    public var diagram: Diagram

    public var bounds: BoardRect? {
        guard let first = diagram.nodes.first else { return nil }
        var minX = first.x
        var minY = first.y
        var maxX = first.x + first.width
        var maxY = first.y + first.height
        for node in diagram.nodes.dropFirst() {
            minX = min(minX, node.x)
            minY = min(minY, node.y)
            maxX = max(maxX, node.x + node.width)
            maxY = max(maxY, node.y + node.height)
        }
        return BoardRect(x: position.x + minX, y: position.y + minY, width: maxX - minX, height: maxY - minY)
    }

    public var isValid: Bool {
        abs(position.x) <= 10_000_000 && abs(position.y) <= 10_000_000 && createdAt.timeIntervalSinceReferenceDate.isFinite
            && diagram.isValid
            && ((try? JSONEncoder().encode(diagram).count) ?? Int.max) <= 850_000
    }

    public init(id: UUID = UUID(), position: BoardPoint = .zero, createdAt: Date = .now, diagram: Diagram) {
        self.id = id
        self.position = position
        self.createdAt = createdAt
        self.diagram = diagram
    }
    private enum CodingKeys: String, CodingKey { case id, position, createdAt, diagram }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        position = try container.decode(BoardPoint.self, forKey: .position)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        diagram = try container.decode(Diagram.self, forKey: .diagram)
        guard isValid else {
            throw DecodingError.dataCorruptedError(forKey: .diagram, in: container, debugDescription: "Diagrama inválido")
        }
    }

}
