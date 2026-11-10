import PDFKit
import Testing

@testable import Mural

/// A busca assíncrona no documento: acha ignorando maiúsculas e acentos, para no teto e cancela de verdade.
@MainActor
@Suite("Busca no documento PDF")
struct PDFDocumentSearchTests {
    /// 10 páginas com 40 linhas de 3 ocorrências cada: 1 200 achados de "palavra".
    private static let manyMatches = Array(
        repeating: (0..<40).map { "linha \($0) com palavra e Palavra e PALAVRA." }.joined(separator: "\n"), count: 10)

    private func finishedSearch(
        _ query: String, in document: PDFDocument, limit: Int = PDFDocumentSearch.maxResults
    ) async -> PDFDocumentSearch {
        let search = PDFDocumentSearch(document: document, query: query, limit: limit)
        search.start()
        _ = await PDFReadingFixtures.wait { search.isFinished }
        return search
    }

    @Test("Acha ignorando maiúsculas e acentos, na ordem das páginas")
    func findsIgnoringCaseAndAccents() async throws {
        let document = try PDFReadingFixtures.document(pages: [
            "Introdução. A ação do usuário é simples.", "AÇÃO em maiúsculas e acao sem acento.", "Terceira página sem nada.",
        ])
        let lower = await finishedSearch("acao", in: document)
        #expect(lower.isFinished)
        #expect(!lower.isCapped)
        #expect(lower.hits.map(\.pageIndex) == [0, 1, 1])
        #expect(lower.hits.map(\.id) == [0, 1, 2])
        #expect(lower.hits.first?.pageLabel == "1")
        #expect(lower.hits.first?.snippet.contains("ação do usuário") == true)
        #expect(lower.selections.count == 3)

        let upper = await finishedSearch("AÇÃO", in: document)
        #expect(upper.hits.count == 3)
    }

    @Test("Sem achado a busca termina vazia")
    func noMatchFinishesEmpty() async throws {
        let document = try PDFReadingFixtures.document(pages: ["Um texto qualquer."])
        let search = await finishedSearch("zzz", in: document)
        #expect(search.isFinished)
        #expect(search.hits.isEmpty)
        #expect(!search.isCapped)
    }

    @Test("A busca para no teto de 500 achados e avisa que havia mais")
    func stopsAtTheCeiling() async throws {
        let document = try PDFReadingFixtures.document(pages: Self.manyMatches)
        let search = await finishedSearch("palavra", in: document)
        #expect(search.isFinished)
        #expect(search.isCapped)
        #expect(search.hits.count == PDFDocumentSearch.maxResults)
        #expect(search.selections.count == PDFDocumentSearch.maxResults)
        #expect(!document.isFinding)
    }

    @Test("Exatamente no teto não conta como passou dele")
    func exactlyAtTheCeilingIsNotCapped() async throws {
        let document = try PDFReadingFixtures.document(pages: ["palavra palavra palavra"])
        let search = await finishedSearch("palavra", in: document, limit: 3)
        #expect(search.hits.count == 3)
        #expect(!search.isCapped)
        let tighter = await finishedSearch("palavra", in: document, limit: 2)
        #expect(tighter.hits.count == 2)
        #expect(tighter.isCapped)
    }

    @Test("Cancelar para a busca de verdade e outra busca no mesmo documento funciona")
    func cancelStopsAndAnotherSearchWorks() async throws {
        let document = try PDFReadingFixtures.document(pages: Self.manyMatches)
        let cancelled = PDFDocumentSearch(document: document, query: "palavra")
        cancelled.start()
        cancelled.cancel()
        #expect(!document.isFinding)
        #expect(!cancelled.isFinished)
        let frozen = cancelled.hits.count
        try await Task.sleep(for: .milliseconds(300))
        #expect(cancelled.hits.count == frozen, "nada chega depois do cancelamento")
        #expect(!cancelled.isFinished)

        let next = await finishedSearch("linha 39", in: document)
        #expect(next.isFinished)
        #expect(next.hits.count == 10)
    }
}
