import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Prévia do diagrama")
struct DiagramPreviewTests {
    private let a = Diagram.Node(id: "a", label: "A", x: 0, y: 0, width: 100, height: 60)
    private let b = Diagram.Node(id: "b", label: "B", x: 200, y: 100, width: 100, height: 60)

    @Test("As pontas da seta são os centros dos nós")
    func endpointsAtRest() {
        let ends = DiagramPreview.endpoints(from: a, to: b)
        #expect(ends.start == CGPoint(x: 50, y: 30) && ends.end == CGPoint(x: 250, y: 130))
    }

}
