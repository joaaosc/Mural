import Foundation
import MuralKit
import Testing

@testable import MuralSearch

struct SearchIndexScopeTests {
    private let casa = BoardID()
    private let trabalho = BoardID()

    private func card(_ board: BoardID, _ name: String, _ title: String) -> SearchDocument {
        SearchDocument(
            id: .item(board, UUID()), boardID: board, boardName: name, kind: .card(.text), title: title, path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [.title: title], updatedAt: Date(timeIntervalSince1970: 1_000))
    }

    private func makeIndex() async -> SearchIndex {
        let index = SearchIndex()
        await index.replace(boardID: casa, documents: [card(casa, "Casa", "Gato da casa"), card(casa, "Casa", "Gato preto")])
        await index.replace(boardID: trabalho, documents: [card(trabalho, "Trabalho", "Gato do escritório")])
        return index
    }

    @Test func buscaRestritaAUmMuralSoTrazOsDocumentosDele() async {
        let index = await makeIndex()
        let query = SearchQuery(parsing: "gato")

        let all = await index.search(query)
        #expect(all.totalHits == 3)
        let scoped = await index.search(query, in: trabalho)
        #expect(scoped.groups.map(\.boardID) == [trabalho])
        #expect(scoped.totalHits == 1)
        #expect(await index.boardIDs(matching: query, in: casa) == [casa])
        #expect(await index.boardIDs(matching: query) == [casa, trabalho])
    }

    @Test func oCorteDeResultadosContaSoOMuralEscolhido() async {
        let index = await makeIndex()

        let scoped = await index.search(SearchQuery(parsing: "gato"), limit: 1, in: casa)

        #expect(scoped.totalHits == 2)
        #expect(scoped.isTruncated)
        #expect(scoped.groups.flatMap(\.hits).count == 1)
    }

    @Test func muralSemIndiceNaoTrazNada() async {
        let index = await makeIndex()

        #expect(await index.search(SearchQuery(parsing: "gato"), in: BoardID()).totalHits == 0)
    }
}
