import Testing

@testable import MuralDiagram

@Suite struct MermaidTests {
    @Test func roundTrip() throws {
        let source = """
            graph LR
            A[Início]
            B{Decisão}
            C((Fim))
            A -->|sim| B
            B --- C
            style B fill:#abc,stroke:#112233,color:black
            """
        let parsed = try Mermaid.parse(source)
        #expect(parsed.nodes.map(\.shape) == [.rectangle, .diamond, .circle])
        #expect(parsed.edges.count == 2)
        #expect(parsed.nodes[1].x > parsed.nodes[0].x)
        #expect(try Mermaid.parse(Mermaid.export(parsed)) == parsed)
    }

    @Test func rejectsUnsupportedSyntaxWithLocation() {
        do {
            _ = try Mermaid.parse("flowchart TB\n  subgraph coisa")
            Issue.record("Sintaxe não suportada foi aceita")
        } catch let error as MermaidError {
            #expect(error.line == 2)
            #expect(error.column == 3)
        } catch {
            Issue.record("Erro inesperado: \(error)")
        }
    }

    @Test func rejectsOversizedInputAndInvalidGeometry() {
        #expect(throws: MermaidError.self) { try Mermaid.parse(String(repeating: "x", count: 1_048_577)) }
        #expect(throws: MermaidError.self) {
            try Mermaid.export(Diagram(nodes: [.init(id: "A", label: "A", width: 0)]))
        }
        #expect(throws: MermaidError.self) {
            try Mermaid.export(Diagram(nodes: [.init(id: "A", label: "A", x: .infinity)]))
        }
    }

    @Test func rejectsInvalidReferencesOnExport() {
        let diagram = Diagram(nodes: [.init(id: "A", label: "A")], edges: [.init(source: "A", target: "B")])
        #expect(throws: MermaidError.self) { try Mermaid.export(diagram) }
    }
}
