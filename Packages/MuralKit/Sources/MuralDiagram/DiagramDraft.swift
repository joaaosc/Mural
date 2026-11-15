import Foundation

public struct DiagramDraft: Sendable {
    public private(set) var diagram: Diagram
    public var source: String
    public private(set) var error: MermaidError?

    public init(diagram: Diagram) throws {
        self.diagram = diagram
        self.source = try Mermaid.export(diagram)
    }

    @discardableResult
    public mutating func apply() -> Bool {
        do {
            var parsed = try Mermaid.parse(source)
            let existing = Dictionary(diagram.nodes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for index in parsed.nodes.indices {
                guard let old = existing[parsed.nodes[index].id] else { continue }
                parsed.nodes[index].x = old.x
                parsed.nodes[index].y = old.y
                parsed.nodes[index].width = old.width
                parsed.nodes[index].height = old.height
                parsed.nodes[index].fontName = old.fontName
                parsed.nodes[index].fontSize = old.fontSize
            }
            Self.placeNewNodes(in: &parsed, keeping: Set(existing.keys))
            diagram = parsed
            error = nil
            return true
        } catch let parseError as MermaidError {
            error = parseError
            return false
        } catch {
            self.error = MermaidError(line: 1, column: 1, message: "Não foi possível ler o diagrama")
            return false
        }
    }

    /// Nó que não existia ganha o primeiro lugar livre, em vez de cair em cima de um nó antigo. Sem nós antigos, o layout do
    /// conversor já separa tudo.
    private static func placeNewNodes(in diagram: inout Diagram, keeping old: Set<String>) {
        guard !old.isEmpty else { return }
        var placed = Diagram(nodes: diagram.nodes.filter { old.contains($0.id) })
        for index in diagram.nodes.indices where !old.contains(diagram.nodes[index].id) {
            let spot = placed.freeSpot(width: diagram.nodes[index].width, height: diagram.nodes[index].height)
            diagram.nodes[index].x = spot.x
            diagram.nodes[index].y = spot.y
            placed.nodes.append(diagram.nodes[index])
        }
    }
}
