import PDFKit
import Testing

@testable import Mural

/// O sumário do PDF achatado para o painel de leitura: ordem, níveis, página de destino e os tetos.
@MainActor
@Suite("Sumário do PDF")
struct PDFOutlineEntryTests {
    private static let pages = ["Um", "Dois", "Três"]

    @Test("Títulos, níveis e páginas de destino saem na ordem em que o documento os lê")
    func flattenKeepsOrderLevelsAndPages() throws {
        let document = try PDFReadingFixtures.document(
            pages: Self.pages,
            outline: [
                PDFFixtureOutline(title: "Capítulo 1", page: 1, children: [PDFFixtureOutline(title: "Seção 1.1", page: 2)]),
                PDFFixtureOutline(title: "Capítulo 2", page: 3),
            ])
        let entries = PDFOutlineEntry.flatten(document.outlineRoot, in: document)
        #expect(entries.map(\.title) == ["Capítulo 1", "Seção 1.1", "Capítulo 2"])
        #expect(entries.map(\.level) == [0, 1, 0])
        #expect(entries.map(\.pageIndex) == [0, 1, 2])
        #expect(entries.map(\.id) == [0, 1, 2])
    }

    @Test("PDF sem sumário dá lista vazia")
    func documentWithoutOutlineIsEmpty() throws {
        let document = try PDFReadingFixtures.document(pages: Self.pages)
        #expect(PDFOutlineEntry.flatten(document.outlineRoot, in: document).isEmpty)
        #expect(PDFOutlineEntry.flatten(nil, in: document).isEmpty)
    }

    @Test("Sumário mais fundo que 8 níveis é cortado no oitavo")
    func levelsStopAtTheCeiling() throws {
        func chain(level: Int) -> PDFFixtureOutline {
            PDFFixtureOutline(title: "Nível \(level)", page: 1, children: level < 11 ? [chain(level: level + 1)] : [])
        }
        let document = try PDFReadingFixtures.document(pages: Self.pages, outline: [chain(level: 0)])
        let entries = PDFOutlineEntry.flatten(document.outlineRoot, in: document)
        #expect(entries.count == PDFOutlineEntry.maxLevels)
        #expect(entries.map(\.level) == Array(0..<PDFOutlineEntry.maxLevels))
    }

    @Test("Sumário com mais de 2 000 entradas é cortado na 2 000ª")
    func entriesStopAtTheCeiling() throws {
        let items = (0..<(PDFOutlineEntry.maxEntries + 50)).map { PDFFixtureOutline(title: "Item \($0)", page: 1 + $0 % 3) }
        let document = try PDFReadingFixtures.document(pages: Self.pages, outline: items)
        let entries = PDFOutlineEntry.flatten(document.outlineRoot, in: document)
        #expect(entries.count == PDFOutlineEntry.maxEntries)
        #expect(entries.last?.title == "Item \(PDFOutlineEntry.maxEntries - 1)")
    }

    @Test("Título vazio vira 'Sem título' e título enorme é cortado")
    func titlesAreSanitized() throws {
        let long = String(repeating: "a", count: 500)
        let document = try PDFReadingFixtures.document(
            pages: Self.pages,
            outline: [PDFFixtureOutline(title: "   ", page: 1), PDFFixtureOutline(title: long, page: 2)])
        let entries = PDFOutlineEntry.flatten(document.outlineRoot, in: document)
        #expect(entries.map(\.title) == [PDFOutlineEntry.untitled, String(long.prefix(PDFOutlineEntry.maxTitleLength))])
    }
}
