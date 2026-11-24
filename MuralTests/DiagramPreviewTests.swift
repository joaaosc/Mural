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
