import Foundation
import MuralDiagram
import Testing

@testable import MuralKit

@Suite struct BoardDiagramTests {
    @Test func encodingAndChanges() throws {
        let empty = Board()
        let encoded = try JSONEncoder().encode(empty)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("diagrams"))
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Olá")]))
        let board = Board(diagrams: [group])
        #expect(board.requiredFormatVersion == 20)
        #expect(try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board)) == board)
        #expect(BoardChanges.between(empty, board).savedDiagramIDs == [group.id])
    }

    @Test func simultaneousChangesKeepBoth() {
        let original = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Original")]))
        var local = original
        local.diagram.nodes[0].label = "Local"
        var remote = original
        remote.diagram.nodes[0].label = "Remoto"
        let result = BoardMerge.apply(.init(savedDiagrams: [remote]), to: Board(diagrams: [local]), base: Board(diagrams: [original]))
        #expect(Set(result.board.diagrams.map { $0.diagram.nodes[0].label }) == ["Local", "Remoto"])
        #expect(result.conflictCopies.count == 1)
    }

    @Test func boardWithoutDiagramsKeepsItsBytes() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var board = Board()
        let plain = try encoder.encode(board)
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Olá")]))
        board.diagrams.append(group)
        board.formatVersion = board.requiredFormatVersion
        board.diagrams.removeAll()
        board.formatVersion = board.requiredFormatVersion
        #expect(try encoder.encode(board) == plain, "sem o último diagrama, o arquivo é o de antes, na mesma versão")
    }

    @Test func fileRoundTripKeepsDiagram() throws {
        let group = BoardDiagram(
            position: BoardPoint(x: 10, y: 20),
            diagram: Diagram(
                nodes: [.init(id: "A", label: "Ação 日本"), .init(id: "B", label: "B", x: 200)],
                edges: [.init(source: "A", target: "B", label: "sim")]))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDiagram-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        try store.save(Board(diagrams: [group]))
        let loaded = try #require(try store.load())
        #expect(loaded.diagrams.map(\.id) == [group.id])
        #expect(loaded.diagrams.map(\.diagram) == [group.diagram] && loaded.diagrams.map(\.position) == [group.position])
        #expect(loaded.formatVersion == 20)
    }

    @Test func readingDropsOnlyTheDiagramBeyondCeilings() throws {
        let good = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "ok")]))
        let bad = BoardDiagram(diagram: Diagram(nodes: [.init(id: "B", label: "longe")]))
        var json = String(decoding: try JSONEncoder().encode(Board(diagrams: [bad, good])), as: UTF8.self)
        // Um "x" fora do teto no primeiro diagrama, escrito direto no JSON.
        let broken = try #require(json.range(of: "\"x\":0"))
        json.replaceSubrange(broken, with: "\"x\":9e9")
        let board = try JSONDecoder().decode(Board.self, from: Data(json.utf8))
        #expect(board.diagrams.map(\.id) == [good.id])
    }

    @Test func diagramCeilingsAreEnforced() {
        var node = Diagram.Node(id: "A", label: "A")
        node.x = 5_000_000
        #expect(!BoardDiagram(diagram: Diagram(nodes: [node])).isValid)
        #expect(!BoardDiagram(position: BoardPoint(x: 50_000_000, y: 0), diagram: Diagram(nodes: [.init(id: "A", label: "A")])).isValid)
        let many = (0...1_000).map { Diagram.Node(id: "N\($0)", label: "n") }
        #expect(!BoardDiagram(diagram: Diagram(nodes: many)).isValid)
    }

    @Test @MainActor func undoAndRedoOfCreateEditAndDelete() throws {
        let model = BoardModel(
            board: Board(),
            store: BoardStore(
                directory: FileManager.default.temporaryDirectory.appendingPathComponent(
                    "MuralDiagram-\(UUID().uuidString)", isDirectory: true)),
            persistence: .deferred)
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Original")]))

        // Criar.
        var before = model.snapshot(diagramIDs: [group.id])
        #expect(model.addDiagram(group))
        let created = try #require(model.edit(since: before))
        let redoCreate = try #require(model.revert(created))
        #expect(model.board.diagrams.isEmpty)
        model.revert(redoCreate)
        #expect(model.board.diagrams == [group])

        // Editar.
        before = model.snapshot(diagramIDs: [group.id])
        var edited = group
        edited.diagram.nodes[0].label = "Editado"
        #expect(model.updateDiagram(edited))
        let editedEdit = try #require(model.edit(since: before))
        let redoEdit = try #require(model.revert(editedEdit))
        #expect(model.board.diagrams[0].diagram.nodes[0].label == "Original")
        model.revert(redoEdit)
        #expect(model.board.diagrams[0].diagram.nodes[0].label == "Editado")

        // Apagar.
        before = model.snapshot(diagramIDs: [group.id])
        #expect(model.deleteDiagram(id: group.id))
        let deleted = try #require(model.edit(since: before))
        let redoDelete = try #require(model.revert(deleted))
        #expect(model.board.diagrams == [edited])
        model.revert(redoDelete)
        #expect(model.board.diagrams.isEmpty)
    }
}
