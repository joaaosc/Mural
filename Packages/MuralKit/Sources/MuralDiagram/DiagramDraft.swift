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

    /// Nó que não existia ganha o primeiro lugar livre de uma grade, em vez de cair em cima de um nó antigo. Sem nós antigos,
    /// o layout do conversor já separa tudo.
    private static func placeNewNodes(in diagram: inout Diagram, keeping old: Set<String>) {
        guard !old.isEmpty else { return }
        var placed = diagram.nodes.filter { old.contains($0.id) }
        for index in diagram.nodes.indices where !old.contains(diagram.nodes[index].id) {
            let width = diagram.nodes[index].width
            let height = diagram.nodes[index].height
            search: for row in 0..<200 {
                for column in 0..<20 {
                    let x = Double(column) * (width + 40)
                    let y = Double(row) * (height + 40)
                    let free = !placed.contains {
                        x < $0.x + $0.width && $0.x < x + width && y < $0.y + $0.height && $0.y < y + height
                    }
                    if free {
                        diagram.nodes[index].x = x
                        diagram.nodes[index].y = y
                        break search
                    }
                }
            }
            placed.append(diagram.nodes[index])
        }
    }
}
