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
}
