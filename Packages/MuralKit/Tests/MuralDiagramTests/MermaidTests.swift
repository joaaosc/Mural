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
            style B fill:#abc,stroke:#112233,color:#000
            """
        let parsed = try Mermaid.parse(source)
        #expect(parsed.nodes.map(\.shape) == [.rectangle, .diamond, .circle])
        #expect(parsed.edges.count == 2)
        #expect(parsed.nodes[1].x > parsed.nodes[0].x)
        #expect(try Mermaid.parse(Mermaid.export(parsed)) == parsed)
    }

    @Test func parsesInlineNodes() throws {
        let diagram = try Mermaid.parse("flowchart LR\nA[Início] --> B{Decisão}\nB --- C((Fim))")
        #expect(diagram.nodes.map(\.label) == ["Início", "Decisão", "Fim"])
        #expect(diagram.nodes.map(\.shape) == [.rectangle, .diamond, .circle])
        #expect(diagram.edges.count == 2)
        #expect(try Mermaid.parse(Mermaid.export(diagram)) == diagram)
    }

    @Test func invalidDraftDoesNotChangeDiagram() throws {
        let original = Diagram(nodes: [.init(id: "A", label: "A", x: 32)])
        var draft = try DiagramDraft(diagram: original)
        let initialApplied = draft.apply()
        #expect(initialApplied)
        #expect(draft.diagram == original)
        draft.source = "flowchart TB\nsubgraph inválido"
        let invalidApplied = draft.apply()
        #expect(!invalidApplied)
        #expect(draft.diagram == original)
        #expect(draft.error?.line == 2)
        draft.source = "flowchart LR\nA[Alterado] --> B{Fim}"
        let validApplied = draft.apply()
        #expect(validApplied)
        #expect(draft.error == nil)
        #expect(draft.diagram.nodes.map(\.label) == ["Alterado", "Fim"])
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

    // MARK: Layout

    private static func boxes(_ diagram: Diagram) -> [(x: Double, y: Double, w: Double, h: Double)] {
        diagram.nodes.map { ($0.x, $0.y, $0.width, $0.height) }
    }

    private static func overlaps(_ diagram: Diagram) -> Bool {
        let boxes = boxes(diagram)
        for i in boxes.indices {
            for j in boxes.indices where j > i {
                let a = boxes[i]
                let b = boxes[j]
                if a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h { return true }
            }
        }
        return false
    }

    @Test(arguments: ["TB", "TD", "BT", "LR", "RL"])
    func layoutHasNoOverlapAndStartsAtOrigin(direction: String) throws {
        let diagram = try Mermaid.parse("flowchart \(direction)\nA --> B\nA --> C\nA --> D\nB --> E\nC --> E")
        #expect(!Self.overlaps(diagram), "nós do mesmo nível não podem se sobrepor em \(direction)")
        #expect(diagram.nodes.map(\.x).min() == 0)
        #expect(diagram.nodes.map(\.y).min() == 0)
    }

    @Test func layoutKeepsWideNodesApart() {
        var diagram = Diagram(
            nodes: ["A", "B", "C"].map { .init(id: $0, label: $0, width: 400) },
            edges: [.init(source: "A", target: "B"), .init(source: "A", target: "C")])
        Mermaid.layout(&diagram)
        #expect(!Self.overlaps(diagram))
    }

    @Test func cyclesAreLaidOutWithoutLoopingForever() throws {
        let diagram = try Mermaid.parse("flowchart TB\nA --> B\nB --> C\nC --> A")
        #expect(diagram.nodes.count == 3)
        #expect(!Self.overlaps(diagram))
    }

    // MARK: Estilos

    @Test func shortHexColorsAreExpanded() throws {
        let diagram = try Mermaid.parse("flowchart TB\nA[A]\nstyle A fill:#abc,stroke:#112233")
        #expect(diagram.nodes[0].style.fill == "#aabbcc")
        #expect(diagram.nodes[0].style.stroke == "#112233")
    }

    @Test func namedColorsAreRejectedWithLocation() {
        do {
            _ = try Mermaid.parse("flowchart TB\nA[A]\nstyle A fill:black")
            Issue.record("cor por nome foi aceita")
        } catch let error as MermaidError {
            #expect(error.line == 3)
            #expect(error.column == 14)
        } catch {
            Issue.record("erro inesperado: \(error)")
        }
    }

    // MARK: Exportação

    @Test(arguments: ["Fim (ok)", "a [b] {c} | d", "", "diz \"oi\"", "Ação — 日本語 😀"])
    func exportKeepsAnyLabel(label: String) throws {
        let diagram = Diagram(
            nodes: [.init(id: "A", label: label), .init(id: "B", label: "B", shape: .diamond)],
            edges: [.init(source: "A", target: "B", label: label)])
        let parsed = try Mermaid.parse(Mermaid.export(diagram))
        #expect(parsed.nodes[0].label == label)
        #expect(parsed.edges[0].label == label)
    }

    @Test func errorsDescribeLineAndColumnInPortuguese() {
        let error = MermaidError(line: 3, column: 7, message: "Cor inválida")
        #expect(error.errorDescription == "Linha 3, coluna 7: Cor inválida.")
    }

    // MARK: Linhas

    @Test func crlfDoesNotDoubleLineNumbers() {
        do {
            _ = try Mermaid.parse("flowchart TB\r\nA[A]\r\nsubgraph x")
            Issue.record("sintaxe não suportada foi aceita")
        } catch let error as MermaidError {
            #expect(error.line == 3)
        } catch {
            Issue.record("erro inesperado: \(error)")
        }
    }

    // MARK: Tetos

    @Test func validationRejectsValuesBeyondCeilings() {
        func diagram(_ change: (inout Diagram.Node) -> Void) -> Diagram {
            var node = Diagram.Node(id: "A", label: "A")
            change(&node)
            return Diagram(nodes: [node])
        }
        #expect(diagram { _ in }.isValid)
        #expect(!diagram { $0.x = 2_000_000 }.isValid)
        #expect(!diagram { $0.y = -2_000_000 }.isValid)
        #expect(!diagram { $0.width = 50_000 }.isValid)
        #expect(!diagram { $0.height = 50_000 }.isValid)
        #expect(!diagram { $0.fontSize = 10_000 }.isValid)
        #expect(!diagram { $0.x = .nan }.isValid)
        #expect(!diagram { $0.width = .infinity }.isValid)
    }

    // MARK: Ida e volta

    @Test func pastedMegabyteOfRepeatedDeclarationsIsRefusedAtTheStatementCeiling() {
        // ~1 MB, abaixo do teto de bytes: a mesma declaração repetida não cria nada e só custava tempo, linha a linha.
        let text = "flowchart TB\n" + String(repeating: "A[x]\n", count: 200_000)
        #expect(text.utf8.count < Mermaid.maximumTextBytes)
        do {
            _ = try Mermaid.parse(text)
            Issue.record("o texto foi aceito inteiro")
        } catch let error as MermaidError {
            #expect(error.line == Mermaid.maximumStatements + 1)
            #expect(error.message.contains("\(Mermaid.maximumStatements)"), "o erro diz o teto: \(error.message)")
        } catch {
            Issue.record("erro inesperado: \(error)")
        }
    }

    @Test func diagramAtEveryCeilingStillRoundTrips() throws {
        let nodes = (0..<1_000).map { Diagram.Node(id: "N\($0)", label: "Nó \($0)", style: .init(fill: "#AABBCC")) }
        let edges = (0..<3_000).map { Diagram.Edge(source: "N\($0 % 1_000)", target: "N\(($0 / 1_000 + 1 + $0) % 1_000)") }
        let diagram = Diagram(nodes: nodes, edges: edges)
        let parsed = try Mermaid.parse(try Mermaid.export(diagram))
        #expect(parsed.nodes.count == 1_000 && parsed.edges == edges)
    }

    @Test func textOverTheByteCeilingSaysTheLimit() {
        #expect(throws: MermaidError(line: 1, column: 1, message: "Texto Mermaid grande demais (limite de 1 MB)")) {
            try Mermaid.parse(String(repeating: "x", count: Mermaid.maximumTextBytes + 1))
        }
    }

    @Test func veryLongLineIsRefusedWithDiagnostic() {
        let text = "flowchart TB\nA[" + String(repeating: "x", count: 5_000) + "]"
        do {
            _ = try Mermaid.parse(text)
            Issue.record("linha enorme foi aceita")
        } catch let error as MermaidError {
            #expect(error.line == 2)
        } catch {
            Issue.record("erro inesperado: \(error)")
        }
    }

    @Test(arguments: ["linha 1\nlinha 2", "a\r\nb", "#quot;", "#35;", "# \"x\" #", "#10;"])
    func exportThenParseIsExactForAwkwardLabels(label: String) throws {
        let diagram = Diagram(
            nodes: [
                .init(id: "A", label: label, style: .init(fill: "#aabbcc", stroke: nil, color: "#000000")),
                .init(id: "B", label: "B", shape: .circle),
            ],
            edges: [.init(source: "A", target: "B", label: label, arrow: false)])
        let expected = try Mermaid.parse(Mermaid.export(diagram))
        #expect(expected.nodes.map(\.label) == [label, "B"])
        #expect(expected.edges == diagram.edges)
        #expect(expected.nodes[0].style == diagram.nodes[0].style)
    }

    @Test func twoStyleLinesOfTheSameNodeAreMerged() throws {
        let diagram = try Mermaid.parse("flowchart TB\nA[A]\nstyle A fill:#111111\nstyle A stroke:#222222")
        #expect(diagram.nodes[0].style == .init(fill: "#111111", stroke: "#222222", color: nil))
    }

    @Test func repeatedDeclarationWithSameLabelIsAcceptedButConflictIsNot() throws {
        let diagram = try Mermaid.parse("flowchart TB\nA[x]\nA[x] --> B[y]")
        #expect(diagram.nodes.count == 2)
        #expect(throws: MermaidError.self) { try Mermaid.parse("flowchart TB\nA[x]\nA[outro]") }
    }

    @Test func exportRefusesWhatCannotComeBackEqual() {
        let diagram = Diagram(nodes: [.init(id: "A", label: "A", style: .init(fill: "#abc"))])
        #expect(throws: MermaidError.self) { try Mermaid.export(diagram) }
    }

    @Test func newNodeAfterApplyDoesNotLandOnAnOldOne() throws {
        let original = Diagram(nodes: [.init(id: "A", label: "A", x: 0, y: 0)])
        var draft = try DiagramDraft(diagram: original)
        draft.source = "flowchart TB\nA[A]\nB[B]\nC[C]"
        let applied = draft.apply()
        #expect(applied)
        let boxes = draft.diagram.nodes
        for i in boxes.indices {
            for j in boxes.indices where j > i {
                let overlap =
                    boxes[i].x < boxes[j].x + boxes[j].width && boxes[j].x < boxes[i].x + boxes[i].width
                    && boxes[i].y < boxes[j].y + boxes[j].height && boxes[j].y < boxes[i].y + boxes[i].height
                #expect(!overlap)
            }
        }
    }
}
