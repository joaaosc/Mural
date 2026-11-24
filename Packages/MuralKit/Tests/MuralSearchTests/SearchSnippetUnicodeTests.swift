import Foundation
import MuralKit
import Testing

@testable import MuralSearch

/// O trecho do resultado troca quebra de linha por espaço e põe reticências nas pontas. Um acento solto (U+0301) ou um
/// modificador de tom de pele logo depois funde-se com esse espaço (ou com a reticência) num `Character` só: as posições do
/// realce têm de ser contadas no texto que a tela mostra, não no original (a queda era "String index is out of bounds").
struct SearchSnippetUnicodeTests {
    private let board = BoardID()

    private func snippet(of text: String, searching term: String) async throws -> SearchSnippet {
        let document = SearchDocument(
            id: .item(board, UUID()), boardID: board, boardName: "Casa", kind: .card(.text), title: "Nota", path: [],
            parentID: nil, colorTag: nil, tags: [], fields: [.title: "Nota", .text: text], updatedAt: Date(timeIntervalSince1970: 1_000))
        let index = SearchIndex()
        await index.replace(boardID: board, documents: [document])
        let hit = try #require(await index.search(SearchQuery(parsing: term)).groups.first?.hits.first)
        return try #require(hit.snippet)
    }

    private func highlighted(_ snippet: SearchSnippet) -> [String] {
        snippet.matches.map { String(snippet.text[$0]) }
    }

    @Test func acentoSoltoDepoisDeQuebraDeLinhaNaoDerrubaARealca() async throws {
        let snippet = try await snippet(of: "Relatorio\n\u{301}anual", searching: "anual")
        #expect(snippet.text == "Relatorio \u{301}anual")
        #expect(highlighted(snippet) == ["anual"])
    }

    @Test func acentoSoltoDepoisDeQuebraDeLinhaWindowsNaoDerruba() async throws {
        let snippet = try await snippet(of: "Relatorio\r\n\u{301}anual final", searching: "anual")
        #expect(snippet.text == "Relatorio \u{301}anual final")
        #expect(highlighted(snippet) == ["anual"])
    }

    @Test func acentoSoltoDepoisDasReticenciasDoInicioNaoDerruba() async throws {
        // O acento fica 75 caracteres antes do achado: é exatamente onde a janela de 80 começa.
        let filler = String(repeating: "palavra ", count: 30)
        let text = filler + "\n\u{301}" + String(repeating: "x", count: 74) + "anual"
        let snippet = try await snippet(of: text, searching: "anual")
        // `hasPrefix` compara Characters, e "…" + acento é um só: confere pelo primeiro escalar.
        #expect(snippet.text.unicodeScalars.first == "\u{2026}")
        #expect(highlighted(snippet) == ["anual"])
    }

    @Test func modificadorDeTomDePeleDepoisDeQuebraDeLinhaNaoDerruba() async throws {
        let snippet = try await snippet(of: "Relatório 👍\n\u{1F3FD}anual", searching: "anual")
        #expect(highlighted(snippet) == ["anual"])
    }

    @Test func emojiComTomDePeleAntesDoAchadoMantemORealce() async throws {
        let snippet = try await snippet(of: "linha um 👍🏽\nanual dois", searching: "anual")
        #expect(snippet.text == "linha um 👍🏽 anual dois")
        #expect(highlighted(snippet) == ["anual"])
    }

    @Test func quebraDeLinhaWindowsViraUmEspacoSoERealcaCerto() async throws {
        let snippet = try await snippet(of: "linha um\r\nanual\r\ndois", searching: "anual")
        #expect(snippet.text == "linha um anual dois")
        #expect(highlighted(snippet) == ["anual"])
    }

    @Test func varioAchadosSeparadosPorQuebrasComAcentoSoltoRealcamTodos() async throws {
        let snippet = try await snippet(of: "gato\n\u{301}gato\n\u{301}gato", searching: "gato")
        #expect(snippet.text == "gato \u{301}gato \u{301}gato")
        #expect(highlighted(snippet) == ["gato", "gato", "gato"])
    }
}
