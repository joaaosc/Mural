import AppKit
import MuralDiagram
import SwiftUI
import Testing

@testable import Mural

@Suite("Editor de diagramas na barra lateral")
@MainActor
struct DiagramEditorLayoutTests {
    /// O editor completo de antes pedia 236 pt no mínimo (medido em 22/11): cabia nos 244 úteis da barra de 280 (280 − 2 × 18 de
    /// margem do painel), mas não nos 204 da barra de 240. O enxuto cabe até nesses 204, com folga na barra nova.
    @Test("Com um nó selecionado e duas conexões, o editor cabe em 204 pt, a largura útil da barra antiga")
    func editorFitsTheSidebarWithRoomToSpare() {
        var diagram = Diagram()
        for shape in [Diagram.Shape.rectangle, .diamond, .circle] { diagram.addNode(shape: shape, label: "Nó") }
        diagram.connect(from: "n1", to: "n2")
        diagram.connect(from: "n2", to: "n3")
        let model = DiagramEditorModel(diagram: diagram)
        model.selectedID = "n2"
        let size = NSHostingController(rootView: DiagramEditorView(model: model)).sizeThatFits(in: CGSize(width: 204, height: 4_000))
        #expect(size.width <= 204.5, "o editor pede \(size.width) pt de largura")
    }
}
