import MuralDiagram
import SwiftUI
import Testing

@testable import Mural

@Suite("Modelo do editor de diagramas")
@MainActor
struct DiagramEditorModelTests {
    @Test("Adicionar, selecionar e remover nó leva as conexões junto")
    func addSelectRemove() {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let first = model.selectedID
        model.addNode(.diamond)
        let second = model.selectedID
        #expect(first != nil && second != nil && first != second)
        model.connectFrom = first
        model.connectTo = second
        model.connect()
        #expect(model.diagram.edges.count == 1)
        model.removeSelectedNode()
        #expect(model.diagram.nodes.count == 1 && model.diagram.edges.isEmpty && model.selectedID == nil)
    }

    @Test("O binding de um nó segue o id, mesmo depois de outro nó sair da lista")
    func bindingFollowsTheID() throws {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let first = try #require(model.selectedID)
        model.addNode(.circle)
        let second = try #require(model.selectedID)
        let label = model.binding(second, \.label, default: "")
        model.selectedID = first
        model.removeSelectedNode()
        label.wrappedValue = "Depois da remoção"
        #expect(model.diagram.node(id: second)?.label == "Depois da remoção")
    }

    @Test("A cor do seletor entra no modelo inteira (#RRGGBB) e pode ser tirada")
    func colorsAreWholeHex() throws {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let id = try #require(model.selectedID)
        let binding = model.colorBinding(id, .fill, fallback: .white)
        binding.wrappedValue = Color(red: 1, green: 0, blue: 0)
        #expect(model.diagram.node(id: id)?.style.fill == "#FF0000")
        #expect(model.hasColor(id, .fill))
        model.clearColor(id, .fill)
        #expect(model.diagram.node(id: id)?.style.fill == nil)
        #expect(model.isValid)
    }

    @Test("Trocar a forma e a família da fonte")
    func shapeAndFont() throws {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let id = try #require(model.selectedID)
        model.binding(id, \.shape, default: .rectangle).wrappedValue = .circle
        model.fontFamilyBinding(id).wrappedValue = "Helvetica"
        #expect(model.diagram.node(id: id)?.shape == .circle && model.diagram.node(id: id)?.fontName == "Helvetica")
        model.fontFamilyBinding(id).wrappedValue = ""
        #expect(model.diagram.node(id: id)?.fontName == nil)
    }

    @Test("Mover e redimensionar respeitam o tamanho mínimo e a origem ao salvar")
    func moveResizeAndNormalize() throws {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let id = try #require(model.selectedID)
        model.move(id, by: CGSize(width: -500, height: -20))
        model.resize(id, by: CGSize(width: -1_000, height: -1_000))
        let node = try #require(model.diagram.node(id: id))
        #expect(node.width == DiagramEditorModel.minimumSide && node.height == DiagramEditorModel.minimumSide)
        #expect(node.x < 0, "o rascunho pode ter x negativo")
        let final = try #require(model.finalDiagram.node(id: id))
        #expect(final.x == 0 && final.y == 0, "ao salvar, a origem é (0, 0)")
    }

    @Test("Mermaid inválido mostra o erro com linha e coluna e não muda o diagrama; válido substitui")
    func mermaidApply() {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let before = model.diagram
        model.source = "flowchart TB\nsubgraph x"
        model.applyMermaid()
        #expect(model.diagram == before)
        #expect(model.error?.hasPrefix("Linha 2, coluna 1") == true)
        model.source = "flowchart LR\nA[Início] --> B{Fim}"
        model.applyMermaid()
        #expect(model.error == nil)
        #expect(model.diagram.nodes.map(\.label).contains("Início"))
    }

    @Test("Reorganizar muda a direção e deixa o diagrama na origem")
    func reorganize() {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        model.addNode(.rectangle)
        model.connectFrom = "n1"
        model.connectTo = "n2"
        model.connect()
        model.layoutDirection = .bt
        model.reorganize()
        #expect(model.diagram.direction == .bt)
        #expect(model.diagram.nodes.map(\.y).min() == 0)
    }
}
