import Foundation
import MuralKit
import Testing

@testable import MuralSearch

struct SearchDocumentTextTests {
    private let board = BoardID()
    private let date = Date(timeIntervalSince1970: 1_000)

    private func pdfCard(_ title: String = "Manual") -> SearchDocument {
        SearchDocument(
            id: .item(board, UUID()), boardID: board, boardName: "Casa", kind: .card(.pdf), title: title, path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [.title: title], updatedAt: date)
    }

    private func text(_ pages: [String], kind: DocumentText.Kind = .pdf, source: String = "a|1|1") -> IndexedDocumentText {
        IndexedDocumentText(
            DocumentText(
                kind: kind, segments: pages.enumerated().map { .init(index: $0.offset, label: "\($0.offset + 1)", text: $0.element) }),
            source: source)
    }

    private func hits(_ index: SearchIndex, _ query: String) async -> [SearchHit] {
        await index.search(SearchQuery(parsing: query)).groups.flatMap(\.hits)
    }

    @Test func consultaAchaOTextoDoDocumentoComTrechoEPagina() async throws {
        let card = pdfCard()
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        #expect(await hits(index, "garantia").isEmpty)

        await index.setDocumentText(
            text(["Introdução ao produto", "A garantia cobre defeitos de fabricação por dois anos."]), for: card.id)

        let found = try #require(await hits(index, "garantia").first)
        #expect(found.document.id == card.id)
        #expect(found.field == .documentText)
        #expect(found.location == SearchLocation(kind: .pdf, index: 1, label: "2"))
        let snippet = try #require(found.snippet)
        #expect(snippet.text.contains("garantia cobre defeitos"))
        #expect(snippet.matches.map { String(snippet.text[$0]) } == ["garantia"])
    }

    @Test func maiusculasEAcentosNaoImportamNoTextoDoDocumento() async throws {
        let card = pdfCard()
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        await index.setDocumentText(text(["Lição de Coração"]), for: card.id)

        #expect(await hits(index, "LICAO").count == 1)
        #expect(await hits(index, "coracao").count == 1)
        #expect(await hits(index, "\"lição de coração\"").count == 1)
        #expect(await hits(index, "xyzção").isEmpty)
    }

    @Test func termoNaoCasaAtravessandoDuasPaginas() async {
        let card = pdfCard()
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        await index.setDocumentText(text(["fim da página um", "dois começa aqui"]), for: card.id)

        #expect(await hits(index, "\"um dois\"").isEmpty)
        #expect(await hits(index, "um").count == 1)
    }

    @Test func exclusaoEOuTambemEnxergamOTextoDoDocumento() async {
        let card = pdfCard()
        let other = pdfCard("Outro")
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card, other])
        await index.setDocumentText(text(["garantia estendida"]), for: card.id)

        // `-garantia` tira o cartão cujo documento tem a palavra; sobra só o outro.
        #expect(await hits(index, "tipo:pdf -garantia").map(\.document.title) == ["Outro"])
        #expect(await hits(index, "garantia OU zzz").map(\.document.title) == ["Manual"])
    }

    @Test func termoPresoAUmCampoNaoOlhaOTextoDoDocumento() async {
        let card = pdfCard()
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        await index.setDocumentText(text(["garantia"]), for: card.id)

        #expect(await hits(index, "título:garantia").isEmpty)
    }

    @Test func tituloContinuaValendoMaisQueOTextoDoDocumento() async {
        let byTitle = pdfCard("Garantia")
        let byText = pdfCard("Manual")
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [byTitle, byText])
        await index.setDocumentText(text(["a garantia vale dois anos"]), for: byText.id)

        #expect(await hits(index, "garantia").map(\.document.title) == ["Garantia", "Manual"])
    }

    @Test func epubMostraOCapitulo() async throws {
        let card = pdfCard("Livro")
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        let chapters = DocumentText(
            kind: .epub,
            segments: [
                .init(index: 0, label: "Começo", text: "Era uma vez"), .init(index: 3, label: "Fim", text: "O dragão dormiu"),
            ])
        await index.setDocumentText(IndexedDocumentText(chapters, source: "l"), for: card.id)

        let found = try #require(await hits(index, "dragao").first)
        #expect(found.location == SearchLocation(kind: .epub, index: 3, label: "Fim"))
    }

    @Test func textoSobreviveAoReindexarOMuralESaiComOCartao() async {
        let card = pdfCard()
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        await index.setDocumentText(text(["garantia"]), for: card.id)

        // Mural relido (mesmo cartão): o texto do documento continua.
        await index.replace(boardID: board, documents: [card])
        #expect(await hits(index, "garantia").count == 1)
        #expect(await index.documentTextSource(for: card.id) == "a|1|1")

        // Cartão apagado: o texto vai junto, e voltar a ter o cartão não ressuscita o texto.
        await index.replace(boardID: board, documents: [])
        await index.replace(boardID: board, documents: [card])
        #expect(await hits(index, "garantia").isEmpty)
        #expect(await index.documentTextSource(for: card.id) == nil)
    }

    @Test func removerOMuralTiraOTextoDosDocumentos() async {
        let card = pdfCard()
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        await index.setDocumentText(text(["garantia"]), for: card.id)

        await index.remove(boardID: board)
        await index.replace(boardID: board, documents: [card])

        #expect(await index.documentTextSource(for: card.id) == nil)
    }

    @Test func cartaoForaDoIndiceOuTextoAlemDoTetoSaoRecusados() async {
        let card = pdfCard()
        let small = SearchIndex(documentByteLimit: 100)
        #expect(await small.setDocumentText(text(["x"]), for: card.id) == false)

        await small.replace(boardID: board, documents: [card])
        #expect(await small.setDocumentText(text(["x"]), for: card.id))
        #expect(await small.setDocumentText(text([String(repeating: "palavra ", count: 50)], source: "grande"), for: card.id) == false)
        // Trocar o texto do MESMO cartão não conta o antigo duas vezes.
        #expect(await small.setDocumentText(text(["y"], source: "b"), for: card.id))
        #expect(await small.documentTextSource(for: card.id) == "b")
    }

    @Test func recusaPeloTetoLembraAFonteETiraOTextoAntigo() async {
        let card = pdfCard()
        let small = SearchIndex(documentByteLimit: 100)
        await small.replace(boardID: board, documents: [card])
        await small.setDocumentText(text(["garantia"]), for: card.id)
        #expect(await hits(small, "garantia").count == 1)

        // O arquivo mudou e o texto novo não cabe: o velho é de uma versão que não existe mais, e a fonte recusada fica lembrada.
        let refused = await small.setDocumentText(text([String(repeating: "palavra ", count: 50)], source: "grande"), for: card.id)
        #expect(refused == false)
        #expect(await hits(small, "garantia").isEmpty)
        #expect(await small.documentTextSource(for: card.id) == "grande")

        // Mural relido com o mesmo cartão: a lembrança fica; o cartão sair do mural a esquece.
        await small.replace(boardID: board, documents: [card])
        #expect(await small.documentTextSource(for: card.id) == "grande")
        await small.replace(boardID: board, documents: [])
        await small.replace(boardID: board, documents: [card])
        #expect(await small.documentTextSource(for: card.id) == nil)
    }

    @Test func memoriaLiberadaDaOutraChanceAoQueFoiRecusado() async {
        let big = pdfCard("Grande")
        let other = pdfCard("Outro")
        let small = SearchIndex(documentByteLimit: 100)
        await small.replace(boardID: board, documents: [big, other])
        await small.setDocumentText(text([String(repeating: "x", count: 30)], source: "o"), for: other.id)
        #expect(await small.setDocumentText(text([String(repeating: "y", count: 40)], source: "g"), for: big.id) == false)
        #expect(await small.documentTextSource(for: big.id) == "g")

        // O outro documento sai do mural: sobra espaço, e a fonte recusada deixa de valer como "já tratada".
        await small.replace(boardID: board, documents: [big])
        #expect(await small.documentTextSource(for: big.id) == nil)
        #expect(await small.setDocumentText(text([String(repeating: "y", count: 40)], source: "g"), for: big.id))
    }

    @Test func galeriaEnxergaMuralComAcertoSoNoTextoDoDocumento() async {
        let card = pdfCard()
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [card])
        await index.setDocumentText(text(["garantia"]), for: card.id)

        #expect(await index.boardIDs(matching: SearchQuery(parsing: "garantia")) == [board])
    }
}
