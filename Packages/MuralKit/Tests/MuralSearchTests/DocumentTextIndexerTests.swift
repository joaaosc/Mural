import Foundation
import MuralKit
import Testing

@testable import MuralSearch

struct DocumentTextIndexerTests {
    private let board = BoardID()

    private func card(kind: ItemKind) -> SearchDocument {
        SearchDocument(
            id: .item(board, UUID()), boardID: board, boardName: "Casa", kind: .card(kind), title: "Documento", path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [.title: "Documento"], updatedAt: Date(timeIntervalSince1970: 1_000))
    }

    private func firstHit(_ index: SearchIndex, _ query: String) async -> SearchHit? {
        await index.search(SearchQuery(parsing: query)).groups.flatMap(\.hits).first
    }

    @Test func indexaUmPDFPelaFilaGravaOCacheEAchaOTermoNaPagina() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A1.pdf")
        DocumentFixtures.writePDF(["capa do manual", "a garantia cobre dois anos"], to: file)
        let document = card(kind: .pdf)
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [document])
        let cache = DocumentTextCache(directory: folder.appendingPathComponent("cache"))
        let indexer = DocumentTextIndexer(index: index, cache: cache)

        await indexer.enqueue([.init(id: document.id, fileURL: file, fileName: "A1.pdf", kind: .pdf)])
        await indexer.waitUntilIdle()

        let hit = try #require(await firstHit(index, "garantia"))
        #expect(hit.location == SearchLocation(kind: .pdf, index: 1, label: "2"))
        let stamp = try #require(DocumentTextCache.stamp(of: file))
        #expect(cache.load(fileName: "A1.pdf", stamp: stamp)?.segments.count == 2)
    }

    @Test func arquivoNaoMudadoLeDoCacheEMudadoRefazAExtracao() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A1.pdf")
        DocumentFixtures.writePDF(["texto original do pdf"], to: file)
        let cache = DocumentTextCache(directory: folder.appendingPathComponent("cache"))
        let document = card(kind: .pdf)
        let job = DocumentTextIndexer.Job(id: document.id, fileURL: file, fileName: "A1.pdf", kind: .pdf)

        // Primeira abertura: extrai e grava o cache.
        let first = SearchIndex()
        await first.replace(boardID: board, documents: [document])
        let firstIndexer = DocumentTextIndexer(index: first, cache: cache)
        await firstIndexer.enqueue([job])
        await firstIndexer.waitUntilIdle()

        // O cache de verdade é trocado por um texto marcado, com o mesmo carimbo: se a segunda abertura achar a marca, leu o
        // cache; se achar o texto do PDF, extraiu de novo.
        let stamp = try #require(DocumentTextCache.stamp(of: file))
        cache.store(
            DocumentText(kind: .pdf, segments: [.init(index: 0, label: "1", text: "texto vindo do cache")]), fileName: "A1.pdf",
            stamp: stamp)
        let second = SearchIndex()
        await second.replace(boardID: board, documents: [document])
        let secondIndexer = DocumentTextIndexer(index: second, cache: cache)
        await secondIndexer.enqueue([job])
        await secondIndexer.waitUntilIdle()
        #expect(await firstHit(second, "vindo") != nil)
        #expect(await firstHit(second, "original") == nil)

        // Arquivo mudado: o carimbo muda, o cache velho não vale e o texto novo entra.
        DocumentFixtures.writePDF(["texto novo e bem mais comprido que o outro"], to: file)
        await secondIndexer.enqueue([job])
        await secondIndexer.waitUntilIdle()
        #expect(await firstHit(second, "comprido") != nil)
        #expect(await firstHit(second, "vindo") == nil)
    }

    @Test func mandarOMesmoArquivoDeNovoNaoRefazONada() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A1.pdf")
        DocumentFixtures.writePDF(["conteúdo"], to: file)
        let document = card(kind: .pdf)
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [document])
        let counter = Counter()
        let indexer = DocumentTextIndexer(index: index, cache: nil, didIndex: { await counter.increment() })
        let job = DocumentTextIndexer.Job(id: document.id, fileURL: file, fileName: "A1.pdf", kind: .pdf)

        await indexer.enqueue([job])
        await indexer.waitUntilIdle()
        await indexer.enqueue([job, job])
        await indexer.waitUntilIdle()

        #expect(await counter.value == 1)
    }

    @Test func indexaEpubEIgnoraArquivoDeNomeComPastaOuInexistente() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("B2.epub")
        try DocumentFixtures.writeEPUB(chapters: [("Começo", "o dragão acordou")], to: file)
        let book = card(kind: .book)
        let sneaky = card(kind: .pdf)
        let missing = card(kind: .pdf)
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [book, sneaky, missing])
        let indexer = DocumentTextIndexer(index: index, cache: nil)

        await indexer.enqueue([
            .init(id: book.id, fileURL: file, fileName: "B2.epub", kind: .epub),
            .init(id: sneaky.id, fileURL: file, fileName: "../B2.epub", kind: .epub),
            .init(id: missing.id, fileURL: folder.appendingPathComponent("nada.pdf"), fileName: "nada.pdf", kind: .pdf),
        ])
        await indexer.waitUntilIdle()

        let hit = try #require(await firstHit(index, "dragao"))
        #expect(hit.document.id == book.id)
        #expect(hit.location == SearchLocation(kind: .epub, index: 0, label: "Começo"))
        #expect(await index.documentTextSource(for: sneaky.id) == nil)
        #expect(await index.documentTextSource(for: missing.id) == nil)
    }

    @Test func pdfProtegidoViraDocumentoSemTextoSemErroENaoSeRepete() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("P.pdf")
        DocumentFixtures.writePDF(["segredo"], to: file, userPassword: "abc")
        let document = card(kind: .pdf)
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [document])
        let indexer = DocumentTextIndexer(index: index, cache: nil)

        await indexer.enqueue([.init(id: document.id, fileURL: file, fileName: "P.pdf", kind: .pdf)])
        await indexer.waitUntilIdle()

        #expect(await firstHit(index, "segredo") == nil)
        // O índice guarda que já tentou: a próxima passada não abre o PDF de novo.
        #expect(await index.documentTextSource(for: document.id) != nil)
    }

    @Test func textoCortadoPeloTempoEntraNoIndiceMasNaoVaiParaOCache() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A1.pdf")
        DocumentFixtures.writePDF(["primeira", "segunda"], to: file)
        let document = card(kind: .pdf)
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [document])
        let cache = DocumentTextCache(directory: folder.appendingPathComponent("cache"))
        var limits = DocumentTextExtractor.Limits()
        limits.maxDuration = .zero
        let indexer = DocumentTextIndexer(index: index, cache: cache, limits: limits)

        await indexer.enqueue([.init(id: document.id, fileURL: file, fileName: "A1.pdf", kind: .pdf)])
        await indexer.waitUntilIdle()

        let stamp = try #require(DocumentTextCache.stamp(of: file))
        #expect(await index.documentTextSource(for: document.id) != nil)
        #expect(cache.load(fileName: "A1.pdf", stamp: stamp) == nil, "o relógio cortou: a próxima abertura refaz")
    }

    @Test func textoCortadoPorTetoFixoVaiParaOCache() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A1.pdf")
        DocumentFixtures.writePDF(["primeira", "segunda"], to: file)
        let document = card(kind: .pdf)
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [document])
        let cache = DocumentTextCache(directory: folder.appendingPathComponent("cache"))
        var limits = DocumentTextExtractor.Limits()
        limits.maxUnits = 1
        let indexer = DocumentTextIndexer(index: index, cache: cache, limits: limits)

        await indexer.enqueue([.init(id: document.id, fileURL: file, fileName: "A1.pdf", kind: .pdf)])
        await indexer.waitUntilIdle()

        let stamp = try #require(DocumentTextCache.stamp(of: file))
        let cached = try #require(cache.load(fileName: "A1.pdf", stamp: stamp))
        #expect(cached.isTruncated && cached.segments.count == 1)
    }

    @Test func documentoRecusadoPeloTetoDeMemoriaNaoEReextraidoACadaPassada() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("A1.pdf")
        DocumentFixtures.writePDF([String(repeating: "palavra ", count: 40)], to: file)
        let document = card(kind: .pdf)
        // Teto de 10 bytes: nenhum texto de verdade cabe.
        let index = SearchIndex(documentByteLimit: 10)
        await index.replace(boardID: board, documents: [document])
        let cache = DocumentTextCache(directory: folder.appendingPathComponent("cache"))
        let indexer = DocumentTextIndexer(index: index, cache: cache)
        let job = DocumentTextIndexer.Job(id: document.id, fileURL: file, fileName: "A1.pdf", kind: .pdf)
        let stamp = try #require(DocumentTextCache.stamp(of: file))

        await indexer.enqueue([job])
        await indexer.waitUntilIdle()
        #expect(cache.load(fileName: "A1.pdf", stamp: stamp) != nil, "a primeira passada extraiu")
        try FileManager.default.removeItem(at: folder.appendingPathComponent("cache"))

        // O cache foi apagado: se a segunda passada extraísse de novo, ele voltaria.
        await indexer.enqueue([job])
        await indexer.waitUntilIdle()
        #expect(cache.load(fileName: "A1.pdf", stamp: stamp) == nil)
        #expect(await firstHit(index, "palavra") == nil)
    }

    @Test func cancelarEsvaziaAFilaESemFilaOIndexadorFicaOcioso() async throws {
        let folder = try DocumentFixtures.makeDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let index = SearchIndex()
        let indexer = DocumentTextIndexer(index: index, cache: nil)
        var jobs: [DocumentTextIndexer.Job] = []
        var documents: [SearchDocument] = []
        for number in 0..<20 {
            let file = folder.appendingPathComponent("\(number).pdf")
            DocumentFixtures.writePDF(["pagina \(number)"], to: file)
            let document = card(kind: .pdf)
            documents.append(document)
            jobs.append(.init(id: document.id, fileURL: file, fileName: "\(number).pdf", kind: .pdf))
        }
        await index.replace(boardID: board, documents: documents)

        await indexer.enqueue(jobs)
        await indexer.cancel()
        await indexer.waitUntilIdle()

        // Pedir de novo depois de cancelar volta a funcionar.
        let again = jobs[0]
        await indexer.enqueue([again])
        await indexer.waitUntilIdle()
        #expect(await index.documentTextSource(for: again.id) != nil)
    }
}

private actor Counter {
    private(set) var value = 0
    func increment() { value += 1 }
}
