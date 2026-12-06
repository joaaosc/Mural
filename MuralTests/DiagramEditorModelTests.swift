import MuralDiagram
import SwiftUI
import Synchronization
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

    @Test("Digitar o texto de um nó não valida o diagrama de novo nem mexe na lista de conexões")
    func typingDoesNotRevalidateNorTouchTheEdgeList() throws {
        var diagram = Diagram()
        for name in ["A", "B", "C"] { diagram.addNode(shape: .rectangle, label: name) }
        diagram.connect(from: "n1", to: "n2")
        let model = DiagramEditorModel(diagram: diagram)
        let label = model.binding("n3", \.label, default: "")
        let validations = model.validationCount
        let changed = Mutex(false)
        withObservationTracking {
            _ = model.edgeRows
        } onChange: {
            changed.withLock { $0 = true }
        }
        for key in 1...20 { label.wrappedValue = String(repeating: "x", count: key) }
        #expect(model.validationCount == validations, "0 validações do modelo em 20 teclas (antes: 1 por tecla no didSet)")
        #expect(!changed.withLock { $0 }, "n3 não aparece em nenhuma conexão: a lista não é refeita")
        let source = model.binding("n1", \.label, default: "")
        source.wrappedValue = "Novo nome"
        #expect(changed.withLock { $0 } && model.edgeRows.first?.sourceName == "Novo nome", "já o nome de um nó ligado atualiza a linha")
    }

    @Test("A conexão tem id estável: apagar outra não muda a linha nem o rótulo em edição")
    func edgeRowsKeepTheirIDs() throws {
        var diagram = Diagram()
        for name in ["A", "B", "C"] { diagram.addNode(shape: .rectangle, label: name) }
        diagram.connect(from: "n1", to: "n2")
        diagram.connect(from: "n2", to: "n3")
        let model = DiagramEditorModel(diagram: diagram)
        let second = try #require(model.edgeRows.last?.id)
        let binding = model.edgeLabelBinding(second)
        model.removeEdge(try #require(model.edgeRows.first?.id))
        binding.wrappedValue = "sim"
        #expect(model.diagram.edges.count == 1 && model.diagram.edges[0].label == "sim", "o rótulo foi para a conexão certa")
        #expect(model.edgeRows.first?.id == second)
    }

    @Test("Reorganizar pode ser desfeito, e outra edição encerra a volta")
    func reorganizeCanBeUndone() throws {
        var diagram = Diagram()
        diagram.addNode(shape: .rectangle, label: "A")
        diagram.addNode(shape: .rectangle, label: "B")
        diagram.connect(from: "n1", to: "n2")
        diagram.updateNode(id: "n2") { $0.x = 700 }
        let model = DiagramEditorModel(diagram: diagram)
        model.reorganize()
        #expect(model.diagram != diagram && model.canUndo)
        model.undo()
        #expect(model.diagram == diagram && !model.canUndo)
        model.reorganize()
        model.move("n1", by: CGSize(width: 5, height: 5))
        #expect(!model.canUndo, "depois de editar, restaurar jogaria a edição fora")
    }

    @Test("Reorganizar duas vezes não perde a volta; remover nó e desligar conexão também se desfazem")
    func undoCoversReorganizeTwiceRemoveNodeAndEdge() throws {
        var diagram = Diagram()
        for name in ["A", "B", "C"] { diagram.addNode(shape: .rectangle, label: name) }
        diagram.connect(from: "n1", to: "n2")
        diagram.connect(from: "n2", to: "n3")
        diagram.updateNode(id: "n3") { $0.x = 900 }
        let model = DiagramEditorModel(diagram: diagram)
        model.reorganize()
        model.reorganize()
        model.undo()
        #expect(model.diagram == diagram, "a segunda reorganização não sobrescreve o instantâneo")
        model.removeEdge(try #require(model.edgeRows.first?.id))
        #expect(model.undoTitle == "Desfazer desligar conexão" && model.diagram.edges.count == 1)
        model.undo()
        #expect(model.diagram == diagram)
        model.selectedID = "n2"
        model.removeSelectedNode()
        #expect(model.diagram.nodes.count == 2 && model.canUndo)
        model.undo()
        #expect(model.diagram == diagram && !model.canUndo)
    }

    @Test("Novo Diagrama zera o rascunho e o desfazer o traz de volta")
    func startOverClearsAndCanBeUndone() {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        model.addNode(.circle)
        let before = model.diagram
        model.startOver()
        #expect(model.diagram.nodes.isEmpty && model.selectedID == nil && model.undoTitle == "Desfazer novo diagrama")
        model.undo()
        #expect(model.diagram == before)
    }

    @Test("Setas do teclado trocam o nó marcado, com volta ao começo")
    func selectNeighborWraps() {
        let model = DiagramEditorModel()
        for _ in 0..<3 { model.addNode(.rectangle) }
        model.selectedID = nil
        model.selectNeighbor(1)
        #expect(model.selectedID == "n1")
        model.selectNeighbor(-1)
        #expect(model.selectedID == "n3")
        model.selectNeighbor(1)
        #expect(model.selectedID == "n1")
    }

    @Test("Nós novos da mesma forma recebem número para não ficarem com o mesmo nome")
    func newNodesGetDistinctNames() {
        let model = DiagramEditorModel()
        for _ in 0..<3 { model.addNode(.rectangle) }
        #expect(model.diagram.nodes.map(\.label) == ["Retângulo", "Retângulo 2", "Retângulo 3"])
    }

    @Test("Nó novo nasce ao lado do selecionado e o primeiro na origem")
    func newNodeStartsBesideTheSelected() throws {
        let model = DiagramEditorModel()
        model.addNode(.rectangle)
        let first = try #require(model.selectedNode)
        #expect(first.x == 0 && first.y == 0)
        model.addNode(.circle)
        let second = try #require(model.selectedNode)
        #expect(second.x == first.x + first.width + 40 && second.y == first.y)
        #expect(model.textFocusRequest == 2)
    }
}
