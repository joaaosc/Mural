import Foundation
import Testing

@testable import MuralKit

/// Um mural grande e legítimo (2 000 cartões, 200 com notas de 20 000 caracteres) cabe no teto de gravação e volta igual.
@Suite("Mural grande")
struct LargeBoardTests {
    static func largeBoard() -> Board {
        var board = PerformanceBoardFixture.make(size: .items2000, mediaDensity: .percent10)
        let longText = String(repeating: "texto longo de nota ", count: 1_000)
        var replaced = 0
        for index in board.items.indices where board.items[index].kind == .text && replaced < 200 {
            board.items[index].text = longText
            replaced += 1
        }
        return board
    }

    @Test("Mural com 2 000 cartões e 200 notas longas grava e relê igual", .timeLimit(.minutes(2)))
    func savesAndReloadsLargeBoard() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralLarge-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let board = Self.largeBoard()
        #expect(board.items.filter { ($0.text?.count ?? 0) == 20_000 }.count == 200)
        let id = BoardID()

        let repository = BoardRepository(rootDirectory: root)
        try await repository.save(id: id, board: board, workspace: .default, manifest: BoardManifest(id: id, name: "Grande"))

        let loaded = try #require(try await BoardRepository(rootDirectory: root).load(id))
        #expect(loaded.snapshot.board.items.count == 2_000)
        #expect(loaded.snapshot.board == board)
    }
}
