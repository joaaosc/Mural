import Foundation
import Testing

@testable import MuralKit

@Suite("Extração em lote de links")
struct WebLinkBatchTests {
    @Test("Extrai vários links por linha, na mesma linha, com marcadores, pontuação e parênteses balanceados")
    func extractsMixedFormats() {
        let input = """
            - https://apple.com
            • www.swift.org/documentation/
            Veja https://en.wikipedia.org/wiki/Swift_(programming_language), e também (https://developer.apple.com).
            <https://example.com/a>; "https://example.com/b"
            """

        let result = WebLinkBatch.parse(input)
        #expect(
            result.drafts.map(\.url.absoluteString) == [
                "https://apple.com",
                "https://www.swift.org/documentation/",
                "https://en.wikipedia.org/wiki/Swift_(programming_language)",
                "https://developer.apple.com",
                "https://example.com/a",
                "https://example.com/b",
            ])
        #expect(result.duplicateCount == 0)
        #expect(result.ignoredLineCount == 0)
        #expect(!result.exceededLimit)
        #expect(!result.inputTruncated)
    }

    @Test("Extrai links Markdown preservando títulos e parênteses balanceados na URL")
    func extractsMarkdownLinksWithTitles() {
        let input = """
            [Documentação Swift](https://swift.org/documentation)
            - [Wikipedia Swift](https://en.wikipedia.org/wiki/Swift_(programming_language))
            [Sem título]() https://example.com/fallback
            """

        let result = WebLinkBatch.parse(input)
        #expect(result.drafts.count == 3)
        #expect(result.drafts[0].title == "Documentação Swift")
        #expect(result.drafts[0].url.absoluteString == "https://swift.org/documentation")
        #expect(result.drafts[1].title == "Wikipedia Swift")
        #expect(result.drafts[1].url.absoluteString == "https://en.wikipedia.org/wiki/Swift_(programming_language)")
        #expect(result.drafts[2].title == nil)
        #expect(result.drafts[2].url.absoluteString == "https://example.com/fallback")
    }

    @Test("Deduplica páginas equivalentes preservando o rascunho mais rico e aplicando enrichments")
    func deduplicatesAndEnriches() throws {
        let safariURL = try #require(URL(string: "https://apple.com/mac"))
        let safariDraft = LinkDraft(url: safariURL, title: "Mac — Apple", summary: "Linha Mac")
        let enrichments = [WebLink.dedupeKey(for: safariURL): safariDraft]

        let input = """
            http://www.apple.com/mac/?utm_source=newsletter
            https://apple.com/mac
            https://swift.org
            [Swift.org](https://www.swift.org/)
            """

        let result = WebLinkBatch.parse(input, enrichments: enrichments)
        #expect(result.drafts.count == 2)
        #expect(result.duplicateCount == 2)
        #expect(result.drafts[0].title == "Mac — Apple")
        #expect(result.drafts[0].summary == "Linha Mac")
        #expect(result.drafts[1].title == "Swift.org")
    }

    @Test("Rejeita esquemas inseguros e credenciais embutidas sem vazar subdomínios internos")
    func rejectsUnsafeSchemesAndCredentials() {
        let input = """
            javascript:alert(1)
            file:///etc/passwd
            data:text/html,<h1>x</h1>
            mailto:www.example.com
            ftp://example.com/file.zip
            https://user:pass@example.com/private
            https://user:www.evil.com@example.com/private
            texto solto sem endereço
            https://ok.example.com
            """

        let result = WebLinkBatch.parse(input)
        #expect(result.drafts.map(\.url.absoluteString) == ["https://ok.example.com"])
        #expect(result.ignoredLineCount == 8)
    }

    @Test("Respeita o teto de links por lote e o teto de bytes de entrada")
    func respectsLimits() {
        let lines = (1...5).map { "https://example.com/\($0)" }.joined(separator: "\n")
        let capped = WebLinkBatch.parse(lines, limit: 3)
        #expect(capped.drafts.count == 3)
        #expect(capped.exceededLimit)

        let hugeLine = String(repeating: "á", count: WebLinkBatch.maximumInputBytes / 2) + "\nhttps://example.com/fim"
        let truncated = WebLinkBatch.parse(hugeLine)
        #expect(truncated.inputTruncated)
    }

    @Test("Acrescentar links ao texto existente evita repetidos e preserva metadados ricos")
    func appendsWithoutDuplicating() throws {
        let first = try #require(URL(string: "https://apple.com"))
        let second = try #require(URL(string: "https://swift.org"))
        let existing = "https://www.apple.com/"

        let merged = WebLinkBatch.appending(
            [LinkDraft(url: first, title: "Apple"), LinkDraft(url: second, title: "Swift")],
            to: existing
        )
        #expect(merged.addedCount == 1)
        #expect(merged.alreadyPresentCount == 1)
        #expect(merged.text == "https://www.apple.com/\nhttps://swift.org")

        let reparsed = WebLinkBatch.parse(merged.text, enrichments: merged.enrichments)
        #expect(reparsed.drafts.map(\.title) == ["Apple", "Swift"])
    }

    @Test("Remover um link pela chave tira todas as ocorrências dele e mantém os demais")
    func removesByDedupeKey() throws {
        let input = """
            https://apple.com
            https://swift.org https://example.com
            http://www.apple.com/?utm_medium=social
            """
        let key = WebLink.dedupeKey(for: try #require(URL(string: "https://apple.com")))
        let cleaned = WebLinkBatch.removing(dedupeKey: key, from: input)
        let reparsed = WebLinkBatch.parse(cleaned)
        #expect(reparsed.drafts.map(\.url.absoluteString) == ["https://swift.org", "https://example.com"])
    }
}
