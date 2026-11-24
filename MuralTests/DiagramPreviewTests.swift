import MuralDiagram
import SwiftUI
import Testing

@testable import Mural

@Suite("Prévia do diagrama")
struct DiagramPreviewTests {
    private let a = Diagram.Node(id: "a", label: "A", x: 0, y: 0, width: 100, height: 60)
    private let b = Diagram.Node(id: "b", label: "B", x: 200, y: 100, width: 100, height: 60)

    @Test("Sem arrasto, as pontas da seta são os centros dos nós vezes o zoom")
    func endpointsAtRest() {
        let ends = DiagramPreview.endpoints(from: a, to: b, scale: 2, drag: nil)
        #expect(ends.start == CGPoint(x: 100, y: 60) && ends.end == CGPoint(x: 500, y: 260))
    }

    @Test("O arrasto desloca só a ponta do nó arrastado, em pontos de tela")
    func endpointsFollowTheDraggedNode() {
        let drag = (id: "b", offset: CGSize(width: 10, height: -5))
        let ends = DiagramPreview.endpoints(from: a, to: b, scale: 2, drag: drag)
        #expect(ends.start == CGPoint(x: 100, y: 60) && ends.end == CGPoint(x: 510, y: 255))
        let source = DiagramPreview.endpoints(from: a, to: b, scale: 2, drag: (id: "a", offset: CGSize(width: 3, height: 4)))
        #expect(source.start == CGPoint(x: 103, y: 64) && source.end == CGPoint(x: 500, y: 260))
    }

    @Test("Crescer um nó move só a ponta dele, pela metade do crescimento, respeitando o mínimo")
    func endpointsFollowTheResizedNode() {
        let grow = (id: "b", offset: CGSize(width: 20, height: 10))
        let ends = DiagramPreview.endpoints(from: a, to: b, scale: 2, drag: nil, grow: grow)
        #expect(ends.start == CGPoint(x: 100, y: 60) && ends.end == CGPoint(x: 510, y: 265))
        let shrink = (id: "b", offset: CGSize(width: -1000, height: -1000))
        let minimum = DiagramPreview.endpoints(from: a, to: b, scale: 2, drag: nil, grow: shrink)
        #expect(minimum.end == CGPoint(x: 440, y: 240))
    }
}

@Suite("Arrasto na prévia com muitos nós")
@MainActor
struct DiagramPreviewDragCostTests {
    @Test("Em 20 passos de arrasto com 200 nós, só o nó arrastado muda de dados")
    func onlyTheDraggedNodeChanges() {
        let nodes = (0..<200).map { Diagram.Node(id: "n\($0)", label: "N\($0)", x: Double($0 * 10), y: 0, width: 100, height: 60) }
        func inputs(step: Int) -> [DiagramNodeInput] {
            nodes.map {
                DiagramNodeInput(
                    node: $0, scale: 1, isSelected: false, showsText: true,
                    dragOffset: $0.id == "n7" ? CGSize(width: Double(step), height: 0) : .zero, growOffset: .zero)
            }
        }
        var reevaluated = 0
        for step in 1...20 { reevaluated += zip(inputs(step: step - 1), inputs(step: step)).filter { $0 != $1 }.count }
        #expect(reevaluated == 20)
    }
}
