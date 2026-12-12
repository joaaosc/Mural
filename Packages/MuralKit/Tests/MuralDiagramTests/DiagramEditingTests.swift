import Testing

@testable import MuralDiagram

@Suite struct DiagramEditingTests {
    /// Fora das macros: `#require` não deixa chamar uma função que muda o valor.
    private static func add(_ diagram: inout Diagram, _ shape: Diagram.Shape, _ label: String) -> String? {
        diagram.addNode(shape: shape, label: label)
    }

    @Test func addNodesNeverOverlapAndGetUniqueIDs() {
        var diagram = Diagram()
        let shapes: [Diagram.Shape] = [.rectangle, .diamond, .circle, .rectangle, .rectangle]
        let ids = shapes.compactMap { diagram.addNode(shape: $0, label: "x") }
        #expect(Set(ids).count == 5)
        for i in diagram.nodes.indices {
            for j in diagram.nodes.indices where j > i {
                let a = diagram.nodes[i]
                let b = diagram.nodes[j]
                let overlap = a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height
                #expect(!overlap)
            }
        }
        #expect(diagram.isValid)
    }

    @Test func addNodeRefusesOversizedLabelsWithoutChangingDiagram() {
        var diagram = Diagram()

        let added = diagram.addNode(shape: .rectangle, label: String(repeating: "a", count: 4_097))

        #expect(added == nil)
        #expect(diagram.nodes.isEmpty)
    }

    @Test func newNodeLandsNearTheAnchorWithoutCoveringOthers() throws {
        var diagram = Diagram()
        diagram.nodes = [Diagram.Node(id: "n1", label: "a", x: 1000, y: 1000)]
        let free = diagram.freeSpot(width: 160, height: 80, near: (x: 5000, y: 5000))
        #expect(free.x == 5000 && free.y == 5000)
        let added = diagram.addNode(shape: .rectangle, label: "b", near: (x: 1000, y: 1000))
        let id = try #require(added)
        let node = try #require(diagram.node(id: id))
        let overlaps = node.x < 1160 && 1000 < node.x + 160 && node.y < 1080 && 1000 < node.y + 80
        #expect(!overlaps)
        #expect(abs(node.x - 1000) <= 400 && abs(node.y - 1000) <= 400, "perto do ponto pedido, não na grade a partir da origem")
    }

    @Test func newNodeNearTheCoordinateLimitStaysValid() throws {
        var diagram = Diagram()
        let edge = Diagram.Limits.coordinate - 1
        // O nó ocupa a âncora: o vizinho livre mais perto (de baixo, no empate) passaria do limite.
        diagram.nodes = [Diagram.Node(id: "n1", label: "a", x: edge, y: edge)]
        let added = diagram.addNode(shape: .rectangle, label: "b", near: (x: edge, y: edge))
        let id = try #require(added)
        let node = try #require(diagram.node(id: id))
        #expect(abs(node.x) <= Diagram.Limits.coordinate && abs(node.y) <= Diagram.Limits.coordinate)
        #expect(diagram.isValid)
    }

    @Test func removingANodeRemovesItsEdges() throws {
        var diagram = Diagram()
        let a = try #require(Self.add(&diagram, .rectangle, "A"))
        let b = try #require(Self.add(&diagram, .rectangle, "B"))
        let c = try #require(Self.add(&diagram, .rectangle, "C"))
        let r1 = diagram.connect(from: a, to: b)
        #expect(r1)
        let r2 = diagram.connect(from: b, to: c)
        #expect(r2)
        let r3 = diagram.removeNode(id: b)
        #expect(r3)
        #expect(diagram.edges.isEmpty && diagram.nodes.count == 2)
        let r4 = diagram.removeNode(id: "inexistente")
        #expect(!r4)
    }

    @Test func connectRefusesSelfDuplicateAndUnknown() throws {
        var diagram = Diagram()
        let a = try #require(Self.add(&diagram, .rectangle, "A"))
        let b = try #require(Self.add(&diagram, .rectangle, "B"))
        let r5 = diagram.connect(from: a, to: a)
        #expect(!r5)
        let r6 = diagram.connect(from: a, to: b)
        #expect(r6)
        let r7 = diagram.connect(from: a, to: b)
        #expect(!r7)
        let r8 = diagram.connect(from: b, to: a)
        #expect(r8, "o sentido contrário é outra conexão")
        let r9 = diagram.connect(from: a, to: "x")
        #expect(!r9)
    }

    @Test func edgeLabel() throws {
        var diagram = Diagram()
        let a = try #require(Self.add(&diagram, .rectangle, "A"))
        let b = try #require(Self.add(&diagram, .rectangle, "B"))
        diagram.connect(from: a, to: b)
        let r11 = diagram.setLabel("sim", onEdgeAt: 0)
        #expect(r11 && diagram.edges[0].label == "sim")
        let r12 = diagram.setLabel("", onEdgeAt: 0)
        #expect(r12 && diagram.edges[0].label == nil)
        let r13 = diagram.setLabel("x", onEdgeAt: 5)
        #expect(!r13)
    }

    @Test func updateNodeKeepsTheDiagramValid() throws {
        var diagram = Diagram()
        let a = try #require(Self.add(&diagram, .rectangle, "A"))
        let r14 = diagram.updateNode(id: a) { $0.shape = .diamond }
        #expect(r14)
        #expect(diagram.node(id: a)?.shape == .diamond)
        let r15 = diagram.updateNode(id: a) { $0.width = -5 }
        #expect(!r15)
        #expect(diagram.node(id: a)?.width == 160, "uma mudança inválida não grava nada")
        let r16 = diagram.updateNode(id: "nada") { $0.label = "x" }
        #expect(!r16)
    }

    @Test func hexColorsAreWholeOrNothing() {
        #expect(Diagram.isHexColor("#a1B2c3"))
        #expect(!Diagram.isHexColor("#f"))
        #expect(!Diagram.isHexColor("#abc"))
        #expect(!Diagram.isHexColor("red"))
    }

    @Test(arguments: [Diagram.Direction.tb, .bt, .lr, .rl])
    func reorganizeStartsAtOriginInEveryDirection(direction: Diagram.Direction) throws {
        var diagram = Diagram()
        let a = try #require(Self.add(&diagram, .rectangle, "A"))
        let b = try #require(Self.add(&diagram, .rectangle, "B"))
        diagram.connect(from: a, to: b)
        diagram.reorganize(direction: direction)
        #expect(diagram.direction == direction)
        #expect(diagram.nodes.map(\.x).min() == 0 && diagram.nodes.map(\.y).min() == 0)
    }

    @Test func normalizeShiftsNegativeCoordinates() {
        var diagram = Diagram(nodes: [.init(id: "A", label: "A", x: -50, y: 20), .init(id: "B", label: "B", x: 100, y: -10)])
        diagram.normalizeToOrigin()
        #expect(diagram.nodes.map(\.x) == [0, 150] && diagram.nodes.map(\.y) == [30, 0])
    }

    @Test func normalizationAndLayoutKeepCoordinatesWithinLimits() {
        var diagram = Diagram(nodes: [
            .init(id: "A", label: "A", x: -Diagram.Limits.coordinate, y: -Diagram.Limits.coordinate),
            .init(id: "B", label: "B", x: Diagram.Limits.coordinate, y: Diagram.Limits.coordinate),
        ])
        diagram.normalizeToOrigin()
        #expect(diagram.nodes.map(\.x) == [-Diagram.Limits.coordinate, Diagram.Limits.coordinate])
        #expect(diagram.nodes.map(\.y) == [-Diagram.Limits.coordinate, Diagram.Limits.coordinate])

        Mermaid.layout(&diagram)
        #expect(diagram.nodes.allSatisfy { abs($0.x) <= Diagram.Limits.coordinate && abs($0.y) <= Diagram.Limits.coordinate })
    }

    @Test func scalingKeepsTheFontInStepAndRespectsCeilings() {
        let diagram = Diagram(nodes: [.init(id: "A", label: "A", x: 10, y: 10, width: 100, height: 50, fontSize: 20)])
        let bigger = diagram.scaled(x: 2, y: 3)
        #expect(bigger.nodes[0].width == 200 && bigger.nodes[0].height == 150 && bigger.nodes[0].fontSize == 40)
        #expect(diagram.scaled(x: 1_000_000, y: 1) == diagram, "além dos tetos, nada muda")
        #expect(diagram.scaled(x: 0, y: 0).nodes[0].width == 20, "fator mínimo 0,2")
    }

    @Test func cornerScaleIsTheDragProjectedOnTheDiagonal() {
        let (width, height) = (300.0, 100.0)
        for k in [0.5, 1, -0.5] {
            let scale = Diagram.cornerScale(dragX: k * width, dragY: k * height, width: width, height: height)
            #expect(abs(scale - (1 + k)) < 1e-9, "na diagonal, k = \(k) dá 1 + k: \(scale)")
        }
        let across = Diagram.cornerScale(dragX: -height, dragY: width, width: width, height: height)
        #expect(abs(across - 1) < 1e-9, "na perpendicular da diagonal, nada muda: \(across)")
        #expect(Diagram.cornerScale(dragX: -10 * width, dragY: -10 * height, width: width, height: height) == 0.2, "piso 0,2")
        #expect(Diagram.cornerScale(dragX: 50, dragY: 50, width: 0, height: 0) == 1, "quadro sem área não escala")
    }

    @Test func cornerDragScalesBoxesAndFontsByTheSameFactor() {
        let diagram = Diagram(nodes: [
            .init(id: "A", label: "A", width: 100, height: 50, fontSize: 20),
            .init(id: "B", label: "B", x: 100, y: 50, width: 100, height: 50, fontSize: 10),
        ])
        // Quadro de 200 × 100: arrastar o canto por metade da diagonal aumenta tudo em 1,5.
        let scale = Diagram.cornerScale(dragX: 100, dragY: 50, width: 200, height: 100)
        let bigger = diagram.scaled(x: scale, y: scale)
        #expect(bigger.nodes.map(\.fontSize) == [30, 15], "a fonte acompanha o fator, sem se redistribuir")
        #expect(bigger.nodes[1].x == 150 && bigger.nodes[1].y == 75 && bigger.nodes[1].width == 150 && bigger.nodes[1].height == 75)
    }
}
