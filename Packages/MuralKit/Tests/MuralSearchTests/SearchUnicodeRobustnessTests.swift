import Foundation
import MuralKit
import Testing

@testable import MuralSearch

/// A busca com o texto que um usuário real coloca nos cartões: acento solto, emoji composto, direita para a esquerda, quebras
/// de linha misturadas, nulo, linha enorme e só espaços. Textos fixos e aleatórios com semente fixa (uma falha se repete e o
/// nome do caso diz qual foi).
///
/// Fora desta lista de propósito: um acento (ou emoji modificado, VS16, ZWJ) logo depois de uma quebra de linha, e uma marca
/// "Prepend" logo antes dela. `SearchIndex.snippet` troca a quebra por um espaço e o espaço gruda na marca, a conta de posições
/// sai do texto mostrado e o processo cai. O conserto está na pasta P01; o caso fica coberto pelo teste desligado no fim do
/// arquivo (D2).
struct SearchHostileText: Sendable, CustomTestStringConvertible {
    let name: String
    let text: String
    var testDescription: String { name }

    /// Gerador com semente: a mesma semente dá sempre a mesma sequência (SplitMix64).
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private static let atoms: [String] = [
        "casa", "Mural", "Olá", "ação", "ÇÃO", "ß", "İstanbul", "ﬁ", "Ａｂｃ", "42", "x", " ", "  ", "\t", ". ", "! ", "? ", "… ", ".",
        "\n", "\n\n", "\r\n", "\r", "\u{2028}", "\u{2029}", "\u{85}", "\u{B}", "\u{C}",
        "\u{301}", "\u{308}", "\u{200D}", "\u{FE0F}", "\u{200B}", "\u{FEFF}", "\u{A0}", "\u{3000}",
        "👍🏽", "👨‍👩‍👧‍👦", "🇧🇷", "1️⃣", "🏳️‍🌈", "😀",
        "שלום", "مرحبا", "\u{202E}", "\u{202C}", "\u{2066}", "\u{2069}",
        "\u{0}", "\u{1}", "\u{7F}", "\u{1B}",
        "# ", "- ", "> ", "```", "**", "==", "`", "|", "---", "[l](u)", "tag:", "-", "\"", "OU ",
    ]

    /// Um acento ou emoji modificado logo depois de uma quebra de linha vira uma marca solta; é o caso do D2, tirado daqui.
    static func avoidingKnownSnippetCrash(_ text: String) -> String {
        var result = ""
        // O começo conta como "depois de quebra": o índice junta os campos de uma lista com "\n", e o texto de um item que começa
        // por marca solta fica logo depois dessa quebra.
        var afterLineBreak = true
        for character in text {
            if afterLineBreak, let first = character.unicodeScalars.first, first.properties.isGraphemeExtend || first.value == 0x200D {
                result.append("x")
            }
            result.append(character)
            afterLineBreak = character.isNewline
        }
        return result
    }

    static func random(seed: UInt64, count: Int = 40) -> String {
        var generator = Seeded(state: seed)
        return avoidingKnownSnippetCrash((0..<count).map { _ in atoms.randomElement(using: &generator)! }.joined())
    }

    static let all: [SearchHostileText] =
        [
            ("acento solto no começo", "\u{301}abc"),
            ("acento solto depois de espaço", "casa \u{301}branca azul"),
            ("só acentos", "\u{301}\u{302}\u{303}"),
            ("emoji com modificador", "Oi 👍🏽 tudo 👋🏿! Mais uma frase aqui."),
            ("emoji ZWJ", "Família 👨‍👩‍👧‍👦 reunida. Outra frase 🏳️‍🌈 aqui."),
            ("bandeiras coladas", "🇧🇷🇺🇸🇯🇵🇧"),
            ("keycaps", "1️⃣ 2️⃣ #️⃣ *️⃣"),
            ("ZWJ solto", "\u{200D}\u{200D}texto\u{200D}"),
            ("hebraico", "שלום עולם. זה טקסט בעברית."),
            ("árabe", "مرحبا بالعالم. هذا نص عربي."),
            ("direita e esquerda misturadas", "abc שלום 123 مرحبا def. Fim."),
            ("controles bidi", "a\u{202E}b\u{202C}c\u{2066}d\u{2069}e"),
            ("CRLF", "a\r\nb\r\n\r\nc"),
            ("CR", "a\rb\r\rc"),
            ("LF e CR", "a\n\rb"),
            ("todas as quebras", "a\r\nb\rc\nd\u{2028}e\u{2029}f\u{85}g"),
            ("nulo no meio", "a\u{0}b\u{0}"),
            ("só nulo", "\u{0}"),
            ("controles", "\u{1}\u{2}\u{7}\u{1B}[31mx\u{7F}"),
            ("só espaços", "     "),
            ("só tabulações", "\t\t\t"),
            ("espaços Unicode", "\u{A0}\u{2003}\u{3000}\u{200B}"),
            ("só quebras", "\n\n\n\r\n\r\n"),
            ("vazio", ""),
            ("Markdown com Unicode", "# Título 👨‍👩‍👧‍👦\n\n- item\u{301}\n- שלום\n\n> citação\n\n```\ncódigo\n```\n"),
            ("linha de 100 mil letras", String(repeating: "a", count: 100_000)),
            ("linha de 100 mil caracteres em palavras", String(repeating: "palavra ", count: 12_500)),
            ("linha de 100 mil emojis", String(repeating: "😀", count: 100_000)),
            ("cascata de acentos", String(repeating: "Z\u{301}\u{302}\u{303}\u{304}\u{305}a\u{306}\u{307} ", count: 4_000)),
        ].map { SearchHostileText(name: $0.0, text: avoidingKnownSnippetCrash($0.1)) }
        + (1...40).map { SearchHostileText(name: "aleatório \($0)", text: random(seed: UInt64($0))) }

    /// Palavras que uma pessoa digitaria: só letras e números, para não virarem operador de busca.
    var words: [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
            .filter { !$0.isEmpty && $0.count < 40 && $0.allSatisfy { $0.isLetter || $0.isNumber } && $0 != "OU" && $0 != "OR" }
    }
}

@Suite("Busca com texto hostil", .timeLimit(.minutes(2)))
struct SearchUnicodeRobustnessTests {
    private let boardID = BoardID()
    private let date = Date(timeIntervalSince1970: 1_000)

    /// Um mural com o texto em todos os lugares onde a busca olha: nota (título, corpo, legenda, etiqueta), post-it, lista e texto livre.
    private func board(for sample: SearchHostileText) -> Board {
        let note = BoardItem(
            kind: .text, title: String(sample.text.prefix(30)), text: sample.text, caption: sample.text,
            tags: [String(sample.text.prefix(20))])
        let sticky = BoardItem(kind: .sticky, title: "", text: sample.text)
        let checklist = BoardItem(
            kind: .checklist, title: String(sample.text.prefix(30)),
            checklist: ChecklistDocument(
                title: String(sample.text.prefix(30)), intro: sample.text,
                sections: [ChecklistSection(title: sample.text, entries: [ChecklistEntry(text: sample.text)])]))
        let folder = BoardItem(kind: .folder, title: String(sample.text.prefix(30)))
        let child = BoardItem(kind: .text, title: "filha", parentID: folder.id, text: sample.text)
        return Board(items: [note, sticky, checklist, folder, child], freeTexts: [BoardFreeText(text: sample.text)])
    }

    private func index(for sample: SearchHostileText) async -> SearchIndex {
        let index = SearchIndex()
        await index.replace(boardID: boardID, board: board(for: sample), name: String(sample.text.prefix(30)), updatedAt: date)
        return index
    }

    @Test("a consulta escrita com qualquer texto vira termos sem valor vazio e sem lado vazio", arguments: SearchHostileText.all)
    func queryParsingIsSane(_ sample: SearchHostileText) {
        for text in [sample.text, "tag:" + sample.text, "\"" + sample.text, "-" + sample.text, sample.text + " OU " + sample.text] {
            let query = SearchQuery(parsing: text)
            #expect(query.alternatives.allSatisfy { !$0.isEmpty }, "\(sample.name)")
            for term in query.terms {
                switch term {
                case .word(let value), .phrase(let value), .excluded(let value), .tag(let value), .board(let value),
                    .folder(let value), .field(_, let value):
                    #expect(!value.isEmpty, "\(sample.name): termo vazio em \(term)")
                case .kind, .color, .has: break
                }
            }
            #expect(SearchQuery(parsing: text) == query, "\(sample.name)")
        }
    }

    @Test(
        "o índice aguenta o texto em todos os campos e qualquer consulta, e o trecho mostrado é coerente", arguments: SearchHostileText.all)
    func searchNeverCrashesAndSnippetsAreCoherent(_ sample: SearchHostileText) async {
        let index = await index(for: sample)
        var queries = [
            "\u{301}", "\n", "\u{0}", "👨‍👩‍👧‍👦", "\u{200D}", "x", "-x", "\"", "tag:", String(sample.text.prefix(300)),
            String(sample.text.prefix(25)),
        ]
        queries += sample.words.prefix(3)
        for text in queries {
            let results = await index.search(SearchQuery(parsing: text))
            _ = await index.boardIDs(matching: SearchQuery(parsing: text))
            for hit in results.groups.flatMap(\.hits) {
                for range in hit.titleMatches {
                    #expect(range.lowerBound < range.upperBound && range.upperBound <= hit.document.title.endIndex, "\(sample.name)")
                }
                guard let snippet = hit.snippet else { continue }
                #expect(!snippet.text.contains { $0.isNewline }, "\(sample.name): quebra de linha no trecho")
                for range in snippet.matches {
                    #expect(range.lowerBound < range.upperBound && range.upperBound <= snippet.text.endIndex, "\(sample.name)")
                    #expect(!snippet.text[range].isEmpty, "\(sample.name)")
                }
            }
        }
    }

    @Test("cada palavra do próprio texto acha o cartão e o trecho realça exatamente essa palavra", arguments: SearchHostileText.all)
    func eachWordFindsItsCardAndIsHighlighted(_ sample: SearchHostileText) async {
        let index = await index(for: sample)
        for word in sample.words.prefix(3) {
            let results = await index.search(SearchQuery(parsing: word))
            let hits = results.groups.flatMap(\.hits)
            #expect(!hits.isEmpty, "\(sample.name): \(word.debugDescription) não achou nada")
            let key = TagName.key(word)
            for hit in hits {
                guard let snippet = hit.snippet else { continue }
                for range in snippet.matches {
                    // O realce cai sobre texto que, sem maiúsculas, acentos e largura, é a palavra buscada.
                    let shown = TagName.key(String(snippet.text[range]))
                    #expect(shown == key, "\(sample.name): realçou \(shown.debugDescription) para \(key.debugDescription)")
                }
            }
        }
    }

    @Test("o filtro por etiqueta, pasta e mural com texto hostil nunca cai", arguments: SearchHostileText.all)
    func operatorsNeverCrash(_ sample: SearchHostileText) async {
        let index = await index(for: sample)
        for operatorName in [
            "tag:", "etiqueta:", "mural:", "pasta:", "tipo:", "cor:", "tem:", "tarefa:", "título:", "texto:", "legenda:", "link:",
        ] {
            // Até 300 caracteres: uma consulta de milhares de palavras é o D3 (teste à parte), e aqui só atrasaria a rodada.
            let head = String(sample.text.prefix(300))
            for value in [head, "\"" + head + "\"", String(sample.text.prefix(10))] {
                let query = SearchQuery(parsing: operatorName + value)
                _ = await index.search(query)
                _ = await index.boardIDs(matching: query)
            }
        }
        _ = await index.tagSummary()
    }

    @Test(
        "a busca aproximada devolve posições crescentes dentro do texto e acha o começo do próprio texto", arguments: SearchHostileText.all)
    func fuzzyMatchPositionsAreSane(_ sample: SearchHostileText) {
        let candidate = FuzzyMatch.Candidate(sample.text)
        let limit = min(sample.text.count, FuzzyMatch.maximumCandidateLength)
        for query in sample.words.prefix(3) + ["\u{301}", "\n", "x"] {
            guard let match = candidate.match(FuzzyMatch.Query(query)) else { continue }
            #expect(match.positions == match.positions.sorted() && Set(match.positions).count == match.positions.count, "\(sample.name)")
            #expect(match.positions.allSatisfy { $0 >= 0 && $0 < limit }, "\(sample.name): posição fora do texto")
        }
        // A primeira palavra do texto, até 20 letras, é subsequência do próprio texto: tem de casar.
        if let first = sample.words.first(where: { sample.text.hasPrefix($0) }) {
            let word = String(first.prefix(20))
            let match = FuzzyMatch.match(word, in: sample.text)
            #expect(match != nil, "\(sample.name): \(word.debugDescription) não casou com o próprio começo")
        }
    }

    @Test("o ranking do Abrir Rápido aguenta qualquer texto como consulta e como candidato", arguments: SearchHostileText.all)
    func fuzzyRankNeverCrashes(_ sample: SearchHostileText) {
        let candidates = SearchHostileText.all.prefix(40).map { FuzzyMatch.Candidate($0.text) }
        let ranked = FuzzyMatch.rank(candidates, query: FuzzyMatch.Query(sample.text), limit: 10)
        #expect(ranked.count <= 10, "\(sample.name)")
        #expect(ranked.map(\.index).allSatisfy { candidates.indices.contains($0) }, "\(sample.name)")
    }

    @Test("um acento solto no começo de um campo só, sem quebra antes dele, não derruba o trecho")
    func leadingMarkInASingleFieldIsSafe() async {
        let document = SearchDocument(
            id: .item(boardID, UUID()), boardID: boardID, boardName: "Casa", kind: .card(.text), title: "t", path: [], parentID: nil,
            colorTag: nil, tags: [], fields: [.title: "t", .text: "\u{301}abc def"], updatedAt: date)
        let index = SearchIndex()
        await index.replace(boardID: boardID, documents: [document])
        let results = await index.search(SearchQuery(parsing: "abc"))
        #expect(results.totalHits == 1)
        #expect(results.groups.first?.hits.first?.snippet?.matches.count == 1)
    }

    @Test("a mesma palavra repetida na consulta realça cada ocorrência uma vez só")
    func repeatedQueryWordHighlightsEachOccurrenceOnce() async throws {
        let index = SearchIndex()
        let note = BoardItem(kind: .text, title: "x", text: "uma casa verde e outra casa azul")
        await index.replace(boardID: boardID, board: Board(items: [note]), name: "m", updatedAt: date)
        let query = SearchQuery(parsing: Array(repeating: "casa", count: 20).joined(separator: " "))
        let results = await index.search(query)
        let snippet = try #require(results.groups.first?.hits.first?.snippet)
        withKnownIssue(
            "D3: com um lado só, os termos repetidos não são unidos; o realce sai repetido e o custo cresce com palavras da consulta × ocorrências"
        ) {
            #expect(Set(snippet.matches).count == snippet.matches.count)
        }
    }

    @Test(
        "D2: o trecho da busca não cai com uma marca Prepend logo antes da quebra de linha",
        .disabled("D2: derruba o processo de teste; ver defeitos-achados.md (pasta P01 conserta o caso do acento)"),
        arguments: ["ab\u{600}\ncd", "ab\u{110BD}\ncd", "ab\n\u{FE0F}cd", "ab\n\u{200D}cd", "ab\u{1F44D}\n\u{1F3FD}cd"])
    func snippetSurvivesLineBreakNextToJoiningMarks(_ text: String) async {
        let index = SearchIndex()
        await index.replace(
            boardID: boardID, board: Board(items: [BoardItem(kind: .text, title: "x", text: text)]), name: "m", updatedAt: date)
        let results = await index.search(SearchQuery(parsing: "cd"))
        #expect(results.totalHits > 0)
    }
}
