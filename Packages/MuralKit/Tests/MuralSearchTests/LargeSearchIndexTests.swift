import Foundation
import MuralKit
import Testing

@testable import MuralSearch

/// Um mural de 2 000 cartões com 200 notas de 20 000 caracteres é indexado inteiro: um termo só da última nota longa a acha.
@Suite("Busca em mural grande")
struct LargeSearchIndexTests {
    @Test("Termo único na última nota longa volta como único resultado", .timeLimit(.minutes(2)))
    func findsTermInTheLastLongNote() async throws {
        var board = PerformanceBoardFixture.make(size: .items2000, mediaDensity: .percent10)
        let filler = String(repeating: "texto longo de nota ", count: 1_000)
        let longNotes = board.items.indices.filter { board.items[$0].kind == .text }.prefix(200)
        #expect(longNotes.count == 200)
        for index in longNotes { board.items[index].text = filler }
        let last = try #require(longNotes.last)
        board.items[last].text = filler + " zzquimera"
        let lastID = board.items[last].id
        let boardID = BoardID()

        let index = SearchIndex()
        await index.replace(boardID: boardID, board: board, name: "Grande", updatedAt: Date(timeIntervalSince1970: 1_000))
        let results = await index.search(SearchQuery(parsing: "zzquimera"))

        let hits = results.groups.flatMap(\.hits)
        #expect(hits.first?.document.id == .item(boardID, lastID))
        #expect(hits.count == 1)
    }
}
