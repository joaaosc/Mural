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
}
