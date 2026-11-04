import Foundation
import MuralKit
import Testing

@testable import MuralSearch

struct SearchIndexTests {
    private let boardA = BoardID()
    private let boardB = BoardID()
    private let old = Date(timeIntervalSince1970: 1_000)
    private let recent = Date(timeIntervalSince1970: 2_000)

    private func card(
        _ board: BoardID, name: String = "Casa", _ title: String, kind: ItemKind = .text, path: [String] = [],
        color: TagColor? = nil, tags: [String] = [], fields: [SearchField: String] = [:], at date: Date? = nil
    ) -> SearchDocument {
        var all = fields
        all[.title] = title
        if !tags.isEmpty { all[.tags] = tags.joined(separator: "\n") }
        return SearchDocument(
            id: .item(board, UUID()), boardID: board, boardName: name, kind: .card(kind), title: title, path: path,
            parentID: nil, colorTag: color, tags: tags, fields: all, updatedAt: date ?? old)
    }

    private func index(_ documents: [SearchDocument]) async -> SearchIndex {
        let index = SearchIndex()
        for id in Set(documents.map(\.boardID)) {
            await index.replace(boardID: id, documents: documents.filter { $0.boardID == id })
        }
        return index
    }

    private func titles(_ results: SearchResults) -> [String] {
        results.groups.flatMap(\.hits).map(\.document.title)
    }

    private func titles(_ documents: [SearchDocument], _ query: String) async -> [String] {
        await titles(index(documents).search(SearchQuery(parsing: query)))
    }

    @Test func consultaVaziaDevolveVazio() async {
        let results = await index([card(boardA, "x")]).search(SearchQuery(parsing: " "))
        #expect(results == .empty)
    }

    @Test func termosSaoCombinadosComE() async {
        let docs = [
            card(boardA, "Um", fields: [.text: "gato preto"]), card(boardA, "Dois", fields: [.text: "gato branco"]),
        ]
        #expect(await titles(docs, "gato preto") == ["Um"])
        #expect(await titles(docs, "gato").count == 2)
    }

    @Test func exclusaoRemove() async {
        let docs = [card(boardA, "Um", fields: [.text: "gato preto"]), card(boardA, "Dois", fields: [.text: "gato branco"])]
        #expect(await titles(docs, "gato -preto") == ["Dois"])
    }

    @Test func fraseExigeAsPalavrasJuntas() async {
        let docs = [card(boardA, "Um", fields: [.text: "em casa andamento"]), card(boardA, "Dois", fields: [.text: "em andamento"])]
        #expect(await titles(docs, "\"em andamento\"") == ["Dois"])
    }

    @Test func etiquetaCasaPorPrefixoENaoNoMeio() async {
        let docs = [card(boardA, "Um", tags: ["Viagem de férias"]), card(boardA, "Dois", tags: ["Minha viagem"])]
        #expect(await titles(docs, "tag:viag") == ["Um"])
        #expect(await titles(docs, "tag:\"viagem de\"") == ["Um"])
    }

    @Test func filtroDeMural() async {
        let docs = [card(boardA, name: "Casa", "Um"), card(boardB, name: "Trabalho", "Dois")]
        #expect(await titles(docs, "mural:trab") == ["Dois"])
    }

    @Test func filtroDePasta() async {
        let docs = [card(boardA, "Um", path: ["Projetos", "Cliente"]), card(boardA, "Dois")]
        #expect(await titles(docs, "pasta:client") == ["Um"])
    }

    @Test func filtroDeTipo() async {
        let free = SearchDocument(
            id: .freeText(boardA, UUID()), boardID: boardA, boardName: "Casa", kind: .freeText, title: "Livre", path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [.text: "Livre"], updatedAt: old)
        let board = SearchDocument(
            id: .board(boardA), boardID: boardA, boardName: "Casa", kind: .board, title: "Casa", path: [], parentID: nil,
            colorTag: nil, tags: [], fields: [.title: "Casa"], updatedAt: old)
        let docs = [card(boardA, "Nota", kind: .text), card(boardA, "Foto", kind: .image), free, board]
        #expect(await titles(docs, "tipo:nota") == ["Nota"])
        #expect(await titles(docs, "tipo:foto") == ["Foto"])
        #expect(await titles(docs, "tipo:texto") == ["Livre"])
        #expect(await titles(docs, "tipo:pasta").isEmpty)
    }

    @Test func filtroDeCor() async {
        let docs = [card(boardA, "Azul", color: .blue), card(boardA, "Sem cor")]
        #expect(await titles(docs, "cor:azul") == ["Azul"])
    }

    @Test func pontuacaoTituloAcimaDeEtiqueta() async {
        let docs = [card(boardA, "Outro", tags: ["gato"]), card(boardA, "gato")]
        #expect(await titles(docs, "gato") == ["gato", "Outro"])
    }

    @Test func pontuacaoEtiquetaAcimaDeLegenda() async {
        let docs = [card(boardA, "Legenda", fields: [.caption: "gato"]), card(boardA, "Etiqueta", tags: ["gato"])]
        #expect(await titles(docs, "gato") == ["Etiqueta", "Legenda"])
    }

    @Test func pontuacaoLegendaAcimaDeCorpo() async {
        let docs = [card(boardA, "Corpo", fields: [.text: "gato"]), card(boardA, "Legenda", fields: [.caption: "gato"])]
        #expect(await titles(docs, "gato") == ["Legenda", "Corpo"])
    }

    @Test func pontuacaoTituloComecaAcimaDeTituloContem() async {
        let docs = [card(boardA, "Meu gato"), card(boardA, "Gato meu")]
        #expect(await titles(docs, "gato") == ["Gato meu", "Meu gato"])
    }

    @Test func valoresDaPontuacao() async throws {
        let docs = [card(boardA, "gato"), card(boardA, "meu gato"), card(boardA, "x", fields: [.text: "gato"])]
        let hits = await index(docs).search(SearchQuery(parsing: "gato")).groups.flatMap(\.hits)
        #expect(hits.map(\.score) == [40, 20, 5])
    }

    @Test func muralApareceQuandoONomeCasa() async throws {
        let board = SearchDocument(
            id: .board(boardA), boardID: boardA, boardName: "Viagem", kind: .board, title: "Viagem", path: [], parentID: nil,
            colorTag: nil, tags: [], fields: [.title: "Viagem"], updatedAt: old)
        let hit = try #require(await index([board]).search(SearchQuery(parsing: "viag")).groups.first?.hits.first)
        #expect(hit.score == 45)
    }

    @Test func desempatePorDataRecente() async {
        let docs = [card(boardA, "gato velho", at: old), card(boardA, "gato novo", at: recent)]
        #expect(await titles(docs, "gato") == ["gato novo", "gato velho"])
    }

    @Test func agrupaPorMuralNaOrdemDoMelhorHit() async {
        let docs = [
            card(boardA, name: "A", "fraco", fields: [.text: "gato"]), card(boardB, name: "B", "gato forte"),
            card(boardA, name: "A", "meu gato"),
        ]
        let results = await index(docs).search(SearchQuery(parsing: "gato"))
        #expect(results.groups.map(\.boardName) == ["B", "A"])
        #expect(results.groups[1].hits.map(\.document.title) == ["meu gato", "fraco"])
    }

    @Test func replaceSubstituiERemoveTira() async {
        let index = await index([card(boardA, "velho")])
        await index.replace(boardID: boardA, documents: [card(boardA, "novo")])
        #expect(await titles(index.search(SearchQuery(parsing: "velho"))).isEmpty)
        #expect(await titles(index.search(SearchQuery(parsing: "novo"))) == ["novo"])
        #expect(await index.indexedBoardIDs == [boardA])
        await index.remove(boardID: boardA)
        #expect(await index.indexedBoardIDs.isEmpty)
        #expect(await titles(index.search(SearchQuery(parsing: "novo"))).isEmpty)
    }

    @Test func replaceComMuralMontaDocumentos() async {
        let index = SearchIndex()
        await index.replace(boardID: boardA, board: Board(items: [BoardItem(kind: .text, title: "Receita")]), name: "Casa", updatedAt: old)
        #expect(await titles(index.search(SearchQuery(parsing: "receita"))) == ["Receita"])
    }

    @Test func limiteCortaETruncaEContaTotal() async {
        let docs = (0..<5).map { card(boardA, "gato \($0)") }
        let results = await index(docs).search(SearchQuery(parsing: "gato"), limit: 3)
        #expect(results.groups.flatMap(\.hits).count == 3)
        #expect(results.totalHits == 5)
        #expect(results.isTruncated)
        let all = await index(docs).search(SearchQuery(parsing: "gato"), limit: 5)
        #expect(!all.isTruncated)
    }

    @Test func resumoDeEtiquetasContaEOrdena() async {
        let docs = [
            card(boardA, "1", tags: ["Viagem", "Casa"]), card(boardA, "2", tags: ["viagem"]),
            card(boardB, "3", tags: ["VIAGEM", "Árvore"]),
        ]
        let summary = await index(docs).tagSummary()
        #expect(summary.map(\.count) == [3, 1, 1])
        #expect(summary[0].id == "viagem")
        #expect(summary.map(\.name).dropFirst() == ["Árvore", "Casa"])
    }

    @Test func trechoTemJanelaDe80ComReticenciasEIntervalosCorretos() async throws {
        let text = String(repeating: "palavra ", count: 30) + "ação final " + String(repeating: "outra ", count: 30)
        let hit = try #require(
            await index([card(boardA, "Nota", fields: [.text: text])]).search(SearchQuery(parsing: "acao")).groups.first?.hits.first)
        #expect(hit.field == .text)
        let snippet = try #require(hit.snippet)
        #expect(snippet.text.hasPrefix("…"))
        #expect(snippet.text.hasSuffix("…"))
        #expect(snippet.text.count <= 82)
        #expect(snippet.matches.map { String(snippet.text[$0]) } == ["ação"])
    }

    @Test func trechoComVariasOcorrenciasRealcaTodasNaJanela() async throws {
        let results = await index([card(boardA, "Nota", fields: [.text: "gato e gato"])]).search(SearchQuery(parsing: "gato"))
        let hit = try #require(results.groups.first?.hits.first)
        let snippet = try #require(hit.snippet)
        #expect(snippet.text == "gato e gato")
        #expect(snippet.matches.count == 2)
    }

    @Test func realceDoTituloCobreAOcorrencia() async throws {
        let hit = try #require(
            await index([card(boardA, "Meu Ação grande")]).search(SearchQuery(parsing: "acao")).groups.first?.hits.first)
        #expect(hit.titleMatches.map { String(hit.document.title[$0]) } == ["Ação"])
        #expect(hit.field == nil)
    }

    @Test func consultaSoDeFiltrosDevolveTudoQuePassa() async {
        let docs = [card(boardA, "Um", tags: ["x"]), card(boardA, "Dois", tags: ["x"]), card(boardA, "Três")]
        #expect(await titles(docs, "tag:x").count == 2)
    }

    @Test("boardIDs(matching:) ignora o corte de resultados")
    func boardIDsIgnoreLimit() async {
        var documents = (0..<5).map { card(boardA, "cadeira \($0)") }
        documents.append(card(boardB, "cadeira azul", at: old))
        let built = await index(documents)
        let limited = await built.search(SearchQuery(parsing: "cadeira"), limit: 2)
        #expect(limited.isTruncated)
        let ids = await built.boardIDs(matching: SearchQuery(parsing: "cadeira"))
        #expect(ids == [boardA, boardB])
        #expect(await built.boardIDs(matching: SearchQuery(parsing: "")).isEmpty)
        #expect(await built.boardIDs(matching: SearchQuery(parsing: "mesa")).isEmpty)
    }
}
