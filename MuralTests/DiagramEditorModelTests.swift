import MuralDiagram
import SwiftUI
import Testing

@testable import Mural

@Suite("Modelo do editor de diagramas")
@MainActor
struct DiagramEditorModelTests {
    @Test("Adicionar, selecionar, ligar pelo “Ligar a…” e remover nó leva as conexões junto")
    func addSelectConnectRemove() throws {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let first = try #require(model.selectedID)
        model.addNode(.diamond)
        let second = try #require(model.selectedID)
        #expect(first != second)
        model.selectedID = nil
        model.connect(to: first)
        #expect(model.diagram.edges.isEmpty, "sem nó selecionado não há de onde ligar")
        model.selectedID = first
        model.connect(to: second)
        #expect(model.diagram.edges.map(\.source) == [first] && model.diagram.edges.map(\.target) == [second])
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

    @Test("Trocar a forma pelo seletor")
    func shape() throws {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let id = try #require(model.selectedID)
        model.binding(id, \.shape, default: .rectangle).wrappedValue = .circle
        #expect(model.diagram.node(id: id)?.shape == .circle)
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

    @Test("Reorganizar usa a direção que o diagrama já tem e o deixa na origem")
    func reorganize() throws {
        var diagram = Diagram(direction: .bt)
        diagram.addNode(shape: .rectangle, label: "A")
        diagram.addNode(shape: .rectangle, label: "B")
        diagram.connect(from: "n1", to: "n2")
        let model = DiagramEditorModel(diagram: diagram)
        model.reorganize()
        #expect(model.diagram.direction == .bt)
        #expect(model.diagram.nodes.map(\.y).min() == 0)
        let source = try #require(model.diagram.node(id: "n1"))
        let target = try #require(model.diagram.node(id: "n2"))
        #expect(target.y < source.y, "de baixo para cima: quem recebe a ligação fica acima")
    }
}
