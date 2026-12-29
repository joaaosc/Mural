import Foundation
import Testing

@testable import MuralKit

@Suite("Destaques de PDF")
struct PDFHighlightTests {
    private static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012ld", number))!
    }

    private static func highlight(
        _ number: Int, page: Int = 0, start: Int = 0, length: Int = 5, color: StickyColor = .yellow, text: String = "trecho"
    ) -> PDFHighlight {
        PDFHighlight(
            id: id(number), page: page, start: start, length: length, color: color,
            createdAt: Date(timeIntervalSinceReferenceDate: Double(number)), text: text)
    }

    // MARK: Normalização

    @Test("Tira página, início ou tamanho inválidos, tamanho zero e página ou intervalo que estoura o inteiro")
    func dropsInvalidRanges() {
        let valid = Self.highlight(1)
        let invalid = [
            Self.highlight(2, page: -1), Self.highlight(3, start: -4), Self.highlight(4, length: 0), Self.highlight(5, length: -2),
            Self.highlight(6, start: Int.max, length: 1), Self.highlight(7, page: Int.max),
        ]
        #expect(PDFHighlight.normalize(invalid + [valid]) == [valid])
        #expect(PDFHighlight.normalize([]).isEmpty)
    }

    @Test("Mantém só o primeiro de cada id")
    func keepsFirstOfEachID() {
        let first = Self.highlight(1, text: "primeiro")
        var second = first
        second.text = "segundo"
        second.color = .pink
        #expect(PDFHighlight.normalize([first, second]) == [first])
    }

    @Test("Corta o trecho em 120 caracteres")
    func cutsTheText() {
        let long = Self.highlight(1, text: String(repeating: "ã", count: 300))
        #expect(PDFHighlight.normalize([long]).first?.text == String(repeating: "ã", count: PDFHighlight.maximumTextLength))
        #expect(PDFHighlight.maximumTextLength == 120)
    }

    @Test("Ordena por página e início; em empate, por criação e id, qualquer que seja a ordem de entrada")
    func ordersByPageAndStart() {
        let items = [
            Self.highlight(1, page: 2, start: 0), Self.highlight(2, page: 0, start: 50), Self.highlight(3, page: 0, start: 10),
            Self.highlight(4, page: 0, start: 10),
        ]
        let expected = [items[2], items[3], items[1], items[0]]
        #expect(PDFHighlight.normalize(items) == expected)
        #expect(PDFHighlight.normalize(items.reversed()) == expected)
    }

    @Test("Teto de 500 por cartão: ficam os do começo do documento; aplicar de novo não muda nada")
    func capsAtFiveHundred() {
        let many = (1...520).map { Self.highlight($0, page: $0, start: 0) }
        let normalized = PDFHighlight.normalize(many)
        #expect(normalized.count == 500 && PDFHighlight.maximumCount == 500)
        #expect(normalized.map(\.page) == Array(1...500))
        #expect(PDFHighlight.normalize(normalized) == normalized)
    }

    // MARK: Junção

    @Test("Os dois lados criam destaques: ficam os dois")
    func bothSidesCreate() {
        let base = Self.highlight(1)
        let mine = Self.highlight(2, start: 10)
        let theirs = Self.highlight(3, start: 20)
        let merged = PDFHighlight.merge(base: [base], local: [base, mine], remote: [base, theirs])
        #expect(merged.map(\.id) == [base, mine, theirs].map(\.id))
    }

    @Test("Apagado de um lado continua apagado, mesmo que o outro lado tenha mudado a cor")
    func deletionSticks() {
        let kept = Self.highlight(1)
        let doomed = Self.highlight(2, start: 10)
        var recolored = doomed
        recolored.color = .blue

        #expect(PDFHighlight.merge(base: [kept, doomed], local: [kept], remote: [kept, doomed]) == [kept], "o local apagou")
        #expect(PDFHighlight.merge(base: [kept, doomed], local: [kept, doomed], remote: [kept]) == [kept], "o remote apagou")
        let deletedHere = PDFHighlight.merge(base: [kept, doomed], local: [kept], remote: [kept, recolored])
        #expect(deletedHere == [kept], "um apagou, o outro recolorou")
        #expect(PDFHighlight.merge(base: [kept, doomed], local: [kept, recolored], remote: [kept]) == [kept])
    }

    @Test("Cor mudada dos dois lados fica a do local; mudada só de um lado vale a desse lado")
    func colorFollowsTheLocalSide() {
        let base = Self.highlight(1, color: .yellow)
        var mine = base
        mine.color = .pink
        var theirs = base
        theirs.color = .green

        #expect(PDFHighlight.merge(base: [base], local: [mine], remote: [theirs]) == [mine])
        #expect(PDFHighlight.merge(base: [base], local: [base], remote: [theirs]) == [theirs])
        #expect(PDFHighlight.merge(base: [base], local: [mine], remote: [base]) == [mine])
    }

    @Test("O resultado não repete ids nem passa do teto, e é o mesmo qualquer que seja a ordem das listas")
    func resultIsNormalized() {
        let a = Self.highlight(1, start: 0)
        let b = Self.highlight(2, start: 10)
        let one = PDFHighlight.merge(base: [], local: [b, a, a], remote: [a])
        let other = PDFHighlight.merge(base: [], local: [a, b], remote: [a, b, b])
        #expect(one == [a, b] && other == [a, b])
    }

    // MARK: Leitura e gravação

    @Test("Sem destaque a chave fica de fora e a lista lê vazia; com destaque, vai e volta igual")
    func encodedOnlyWhenPresent() throws {
        let plain = BoardItem(kind: .pdf, title: "PDF", fileName: "a.pdf")
        let plainObject = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        #expect(plainObject["highlights"] == nil)
        #expect(try JSONDecoder().decode(BoardItem.self, from: JSONEncoder().encode(plain)).highlights.isEmpty)

        var marked = plain
        marked.highlights = [Self.highlight(1, page: 3, start: 7, length: 9, color: .blue, text: "algo")]
        let data = try JSONEncoder().encode(marked)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect((object["highlights"] as? [Any])?.count == 1)
        #expect(try JSONDecoder().decode(BoardItem.self, from: data) == marked)
    }

    @Test("Um destaque ilegível some e o cartão e os outros destaques ficam")
    func unreadableHighlightIsDropped() throws {
        let good = Self.highlight(1, page: 1, start: 2, length: 3)
        var object = try #require(
            try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(BoardItem(kind: .pdf, title: "PDF", fileName: "a.pdf", highlights: [good]))) as? [String: Any])
        var elements = try #require(object["highlights"] as? [[String: Any]])
        var unknownColor = elements[0]
        unknownColor["color"] = "magenta"
        var missingField = elements[0]
        missingField["length"] = nil
        object["highlights"] = [unknownColor, elements.removeFirst(), missingField, "lixo", 7] as [Any]

        let item = try JSONDecoder().decode(BoardItem.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(item.title == "PDF")
        #expect(item.highlights == [good])
    }
}
