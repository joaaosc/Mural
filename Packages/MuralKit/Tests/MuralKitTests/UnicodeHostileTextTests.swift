import Foundation
import StretchText
import Testing

@testable import MuralKit

/// Texto que um usuário real cola e que nenhum teste de domínio costuma usar: acento solto, emoji composto, direita para a
/// esquerda, quebras de linha misturadas, nulo, linha enorme e só espaços. Os textos são fixos (a lista abaixo) e aleatórios com
/// semente fixa, então uma falha repete sempre e o nome do caso diz qual foi.
struct HostileText: Sendable, CustomTestStringConvertible {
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
        "# ", "## ", "- ", "- [ ] ", "- [x] ", "1. ", "> ", "```", "~~~", "**", "==", "`", "|", "---", "[l](u)", "![a](b.png)",
    ]

    /// `count` pedaços sorteados e colados.
    static func random(seed: UInt64, count: Int = 40) -> String {
        var generator = Seeded(state: seed)
        return (0..<count).map { _ in atoms.randomElement(using: &generator)! }.joined()
    }

    static let fixed: [HostileText] = [
        .init(name: "acento solto no começo", text: "\u{301}abc"),
        .init(name: "acento solto depois de quebra", text: "linha\n\u{301}outra"),
        .init(name: "acento solto depois de CRLF", text: "a\r\n\u{308}b"),
        .init(name: "só acentos", text: "\u{301}\u{302}\u{303}"),
        .init(name: "emoji com modificador", text: "Oi 👍🏽 tudo 👋🏿! Mais uma frase aqui."),
        .init(name: "emoji ZWJ", text: "Família 👨‍👩‍👧‍👦 reunida. Outra frase 🏳️‍🌈 aqui."),
        .init(name: "bandeiras coladas", text: "🇧🇷🇺🇸🇯🇵🇧"),
        .init(name: "keycaps", text: "1️⃣ 2️⃣ #️⃣ *️⃣"),
        .init(name: "ZWJ solto", text: "\u{200D}\u{200D}texto\u{200D}"),
        .init(name: "hebraico", text: "שלום עולם. זה טקסט בעברית."),
        .init(name: "árabe", text: "مرحبا بالعالم. هذا نص عربي."),
        .init(name: "direita e esquerda misturadas", text: "abc שלום 123 مرحبا def. Fim."),
        .init(name: "controles bidi", text: "a\u{202E}b\u{202C}c\u{2066}d\u{2069}e"),
        .init(name: "CRLF", text: "a\r\nb\r\n\r\nc"),
        .init(name: "CR", text: "a\rb\r\rc"),
        .init(name: "LF e CR", text: "a\n\rb"),
        .init(name: "todas as quebras", text: "a\r\nb\rc\nd\u{2028}e\u{2029}f\u{85}g"),
        .init(name: "nulo no meio", text: "a\u{0}b\u{0}"),
        .init(name: "só nulo", text: "\u{0}"),
        .init(name: "controles", text: "\u{1}\u{2}\u{7}\u{1B}[31mx\u{7F}"),
        .init(name: "só espaços", text: "     "),
        .init(name: "só tabulações", text: "\t\t\t"),
        .init(name: "espaços Unicode", text: "\u{A0}\u{2003}\u{3000}\u{200B}"),
        .init(name: "só quebras", text: "\n\n\n\r\n\r\n"),
        .init(name: "vazio", text: ""),
        .init(name: "Markdown com Unicode", text: "# Título 👨‍👩‍👧‍👦\n\n- item\u{301}\n- שלום\n\n> \u{301}citação\n\n```\ncódigo\n```\n"),
        .init(name: "linha de 100 mil letras", text: String(repeating: "a", count: 100_000)),
        .init(name: "linha de 100 mil caracteres em palavras", text: String(repeating: "palavra ", count: 12_500)),
        .init(name: "linha de 100 mil caracteres em frases", text: String(repeating: "Frase curta. ", count: 7_700)),
        .init(name: "linha de 100 mil emojis", text: String(repeating: "😀", count: 100_000)),
        .init(
            name: "texto em cascata de acentos",
            text: String(repeating: "Z\u{301}\u{302}\u{303}\u{304}\u{305}a\u{306}\u{307} ", count: 4_000)),
        .init(name: "um caractere com 20 mil acentos", text: "e" + String(repeating: "\u{301}", count: 20_000)),
    ]

    static let randomized: [HostileText] = (1...30).map { HostileText(name: "aleatório \($0)", text: random(seed: UInt64($0))) }

    static let all: [HostileText] = fixed + randomized

    /// Os casos que são só espaço em branco (o que `trimmingCharacters(in: .whitespacesAndNewlines)` apaga).
    static let blank: [HostileText] = all.filter { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

/// Os bytes são iguais. `==` de `String` compara por equivalência canônica ("é" decomposto vale "é" composto) e esconde uma troca
/// de forma de Unicode: para "o texto não mudou" a comparação é por UTF-8.
func scalars(_ text: String) -> String {
    text.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " ")
}

func sameBytes(_ lhs: String, _ rhs: String) -> Bool {
    lhs.utf8.elementsEqual(rhs.utf8)
}

@Suite("Texto hostil: segmentação, dobra e leitura da nota", .timeLimit(.minutes(2)))
struct UnicodeSegmentationTests {
    @Test("a segmentação reproduz o texto byte a byte e sem buracos", arguments: HostileText.all)
    func segmentationReproducesText(_ sample: HostileText) {
        let segments = TextSegmenter.segment(sample.text).segments
        let joined = segments.map(\.text).joined()
        let reproduced = sameBytes(joined, sample.text)
        #expect(reproduced, "\(sample.name)")
        var cursor = 0
        var contiguous = true
        for segment in segments {
            if segment.utf8Range.lowerBound != cursor { contiguous = false }
            cursor = segment.utf8Range.upperBound
        }
        #expect(contiguous && cursor == sample.text.utf8.count, "\(sample.name)")
    }

    @Test("dobrar e abrir a nota nunca cai e cobre o texto inteiro", arguments: HostileText.all)
    func foldingKeepsEveryBlock(_ sample: HostileText) {
        for result in [NoteFolding.fold(sample.text, record: nil), NoteFolding.unfolded(sample.text)] {
            let index = NoteReadingIndex(result: result)
            #expect(index.headings.map(\.id) == Array(index.headings.indices), "\(sample.name)")
            let known = Set(index.blocks.map(\.id))
            #expect(index.headings.allSatisfy { known.contains($0.block) }, "\(sample.name)")
            #expect(index.visibleHeadings(collapsed: Set(index.headings.map(\.id))).count <= index.headings.count, "\(sample.name)")
            for heading in index.headings { _ = index.ancestorIDs(of: heading.id) }
        }
    }

    @Test("a busca da nota acha cada palavra do próprio texto e o trecho cabe no bloco", arguments: HostileText.all)
    func readingSearchFindsItsOwnWords(_ sample: HostileText) {
        let index = NoteReadingIndex(result: NoteFolding.fold(sample.text, record: nil))
        let plain = index.blocks.filter { if case .image = $0.kind { false } else { true } }
        var queried = 0
        for block in plain {
            // Palavras que a pessoa digitaria: com letra ou número, sem sinal solto no começo (um acento sozinho não é palavra).
            let words = block.plainText.split(whereSeparator: \.isWhitespace).map(String.init)
                .filter { $0.first?.isLetter == true || $0.first?.isNumber == true }
            guard let word = words.first(where: { $0.count < 40 }) else { continue }
            queried += 1
            let outcome = index.search(word)
            let found = outcome.hits.contains { $0.match.block == block.id }
            #expect(found, "\(sample.name): palavra \(word.debugDescription) não achada no bloco \(block.id)")
            for hit in outcome.hits {
                let count = index.blocks.first { $0.id == hit.match.block }?.plainText.count ?? -1
                let inRange = hit.match.range.lowerBound >= 0 && hit.match.range.upperBound <= count
                #expect(inRange && !hit.snippet.isEmpty, "\(sample.name): achado fora do bloco ou trecho vazio")
            }
            if queried == 3 { break }
        }
    }

    @Test("a busca da nota com consulta estranha nunca cai", arguments: HostileText.all)
    func readingSearchSurvivesStrangeQueries(_ sample: HostileText) {
        let index = NoteReadingIndex(result: NoteFolding.fold(sample.text, record: nil))
        for query in ["\u{301}", "\n", "\u{0}", "👨‍👩‍👧‍👦", "\u{200D}", " ", "", sample.text.prefix(30).description] {
            let outcome = index.search(query)
            #expect(outcome.hits.count <= NoteReadingIndex.maximumHits, "\(sample.name)")
        }
    }
}

@Suite("Texto hostil: exportação, títulos e miniatura", .timeLimit(.minutes(2)))
struct UnicodeExportTests {
    private static func note(_ text: String, title: String = "") -> BoardItem {
        BoardItem(kind: .text, title: title, text: text)
    }

    private static func export(_ item: BoardItem) -> String {
        NoteMarkdownExport.markdown(for: item, cardLine: { _, title in title }, imagePath: { _ in nil })
    }

    /// As linhas sem os espaços do fim, que a exportação pode acrescentar (quebra explícita), e sem as linhas vazias do fim.
    private static func lines(_ text: String) -> [String] {
        var result = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
            String(line.reversed().drop { $0 == " " }.reversed())
        }
        while result.last == "" { result.removeLast() }
        return result
    }

    @Test("a exportação em Markdown só acrescenta quebras explícitas e a quebra final", arguments: HostileText.all)
    func markdownExportKeepsTheLines(_ sample: HostileText) {
        // Sem linha de imagem nem cerca de código: nesses a exportação pode reescrever o texto de propósito.
        guard !sample.text.contains("![") && !sample.text.contains("```") && !sample.text.contains("~~~") else { return }
        let output = Self.export(Self.note(sample.text))
        if sample.text.isEmpty {
            #expect(output.isEmpty, "\(sample.name)")
            return
        }
        #expect(output.last?.isNewline == true, "\(sample.name): sem quebra final")
        let expected = Self.lines(sample.text)
        let actual = Self.lines(output)
        #expect(actual == expected, "\(sample.name)")
    }

    @Test("exportar duas vezes dá o mesmo texto da primeira", arguments: HostileText.all)
    func markdownExportIsStable(_ sample: HostileText) {
        guard !sample.text.contains("![") && !sample.text.contains("```") && !sample.text.contains("~~~") else { return }
        let once = Self.export(Self.note(sample.text))
        let twice = Self.export(Self.note(once))
        let same = sameBytes(once, twice)
        #expect(same, "\(sample.name)")
    }

    @Test("a exportação da nota inteira (linhas internas, título e lista) nunca cai", arguments: HostileText.all)
    func fullExportNeverCrashes(_ sample: HostileText) {
        let note = Self.note(sample.text, title: sample.text.prefix(40).description)
        _ = Self.export(note)
        _ = NoteMarkdownExport.musicSnapshots(in: note)
        _ = NoteMarkdownExport.hasDerivedTitle(note)
        _ = NoteMarkdownExport.escapingLeadingMarker(of: sample.text)
        _ = NoteMarkdownExport.escaped(sample.text)
        let sticky = BoardItem(kind: .sticky, title: sample.text, text: sample.text)
        _ = Self.export(sticky)
        let list = BoardItem(kind: .checklist, title: sample.text, checklist: ChecklistParser.parse(sample.text))
        _ = Self.export(list)
        _ = NoteExport.blocks(for: note)
        _ = NoteExport.blocks(for: sticky)
        _ = NoteExport.blocks(for: list)
    }

    @Test("o título derivado do texto não é repetido na exportação", arguments: HostileText.all)
    func derivedTitleIsNotRepeated(_ sample: HostileText) {
        let derived = Self.note(sample.text, title: ContentClassifier.title(forText: sample.text))
        #expect(NoteMarkdownExport.hasDerivedTitle(derived), "\(sample.name)")
        let withTitle = Self.export(derived)
        let without = Self.export(Self.note(sample.text))
        let same = sameBytes(withTitle, without)
        #expect(same, "\(sample.name)")
    }

    @Test("o texto escapado volta ao texto com os espaços normalizados", arguments: HostileText.all)
    func escapedRoundTrips(_ sample: HostileText) {
        let escaped = NoteMarkdownExport.escaped(sample.text)
        let noWhitespaceRuns = !escaped.contains { $0.isNewline } && !escaped.contains("  ")
        #expect(noWhitespaceRuns, "\(sample.name)")
        var unescaped = ""
        var pending = false
        for character in escaped {
            if pending {
                unescaped.append(character)
                pending = false
            } else if character == "\\" {
                pending = true
            } else {
                unescaped.append(character)
            }
        }
        let expected = sample.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let same = sameBytes(unescaped, expected)
        #expect(same && !pending, "\(sample.name)")
    }

    @Test("o título sugerido nunca é vazio, nem passa do teto, nem tem quebra de linha", arguments: HostileText.all)
    func suggestedTitleIsSane(_ sample: HostileText) {
        let title = ContentClassifier.title(forText: sample.text)
        #expect(!title.isEmpty, "\(sample.name)")
        #expect(title.count <= 49, "\(sample.name): \(title.count) caracteres")
        #expect(!title.contains { $0.isNewline }, "\(sample.name)")
        #expect(!ContentClassifier.title(forText: sample.text, limit: 5).isEmpty, "\(sample.name)")
        _ = ContentClassifier.kind(forText: sample.text)
        _ = ContentClassifier.pasteChoice(forText: sample.text)
    }

    @Test("só espaços e quebras não geram bloco de exportação nem título vazio", arguments: HostileText.blank)
    func blankTextHasNoBlocks(_ sample: HostileText) {
        #expect(NoteExport.blocks(for: Self.note(sample.text)).isEmpty, "\(sample.name)")
        #expect(ContentClassifier.title(forText: sample.text) == "Nota", "\(sample.name)")
    }

    @Test("a estimativa da miniatura é coerente e o começo cortado é um prefixo do texto", arguments: HostileText.all)
    func previewMeasureIsConsistent(_ sample: HostileText) {
        for folds in [true, false] {
            let outline = NoteCardPreview.Outline(sample.text, folds: folds)
            let measure = NoteCardPreview.measure(sample.text, title: sample.text.prefix(20).description, width: 216, height: 216)
            #expect(measure.visibleBlocks <= measure.totalBlocks, "\(sample.name)")
            #expect(measure.headBlocks <= measure.totalBlocks && measure.hiddenLines >= 0 && measure.visibleLines >= 0, "\(sample.name)")
            #expect(measure.totalBlocks == NoteCardPreview.Outline(sample.text).blocks.count, "\(sample.name)")
            for count in [0, 1, 2, outline.blocks.count, outline.blocks.count + 1] {
                let head = outline.head(of: sample.text, blocks: count)
                let isPrefix = sample.text.utf8.starts(with: head.utf8)
                #expect(isPrefix, "\(sample.name): começo de \(count) blocos não é prefixo do texto")
            }
            let folded = NoteCardPreview.foldHead(outline.head(of: sample.text, blocks: 2), keySentences: nil, recordMatchesFullText: false)
            _ = NoteReadingIndex(result: folded)
        }
        _ = NoteCardPreview.titleLines(of: sample.text, width: 216, metrics: .miniature)
    }
}

@Suite("Texto hostil: etiquetas, listas, monograma e junção", .timeLimit(.minutes(2)))
struct UnicodeSmallPiecesTests {
    /// Um espaço em branco logo antes de uma marca que se cola ao caractere anterior (acento combinante, variante de emoji, ZWJ).
    /// É o que `TagName.normalize` não segura (D1, ver o teste logo abaixo); a propriedade abaixo pula esses textos.
    private static func hasMarkAfterWhitespace(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        return zip(scalars, scalars.dropFirst()).contains { previous, next in
            previous.properties.isWhitespace && (next.properties.isGraphemeExtend || next.value == 0x200D)
        }
    }

    @Test("etiquetas normalizadas respeitam os tetos e normalizar de novo não muda nada", arguments: HostileText.all)
    func tagsAreNormalized(_ sample: HostileText) {
        let tags = [sample.text, "#" + sample.text, sample.text.prefix(60).description, "  \(sample.text.prefix(10))  "]
        let once = TagName.normalize(tags)
        #expect(once.count <= TagName.maximumCount, "\(sample.name)")
        #expect(once.allSatisfy { $0.count <= TagName.maximumLength && !$0.isEmpty }, "\(sample.name)")
        #expect(once.allSatisfy { !$0.contains { $0.isNewline } }, "\(sample.name)")
        #expect(Set(once.map(TagName.key)).count == once.count, "\(sample.name): duas grafias da mesma etiqueta")
        guard !Self.hasMarkAfterWhitespace(sample.text) else { return }
        #expect(TagName.normalize(once) == once, "\(sample.name): \(once.map(scalars)) -> \(TagName.normalize(once).map(scalars))")
    }

    @Test("etiqueta com quebra de linha e acento solto logo depois muda ao ser normalizada de novo")
    func tagWithMarkAfterLineBreakIsNotStable() {
        let once = TagName.normalize(["viagem\n\u{301}a", "ônibus\t\u{308}x"])
        withKnownIssue(
            "D1: `Character.isWhitespace` olha só o primeiro escalar; ao juntar com espaço, o acento solto gruda nele e a segunda passada o joga fora"
        ) {
            #expect(TagName.normalize(once) == once)
        }
    }

    @Test("os itens da lista lida do texto não mudam quando ela é escrita e lida de novo", arguments: HostileText.all)
    func checklistRoundTrips(_ sample: HostileText) {
        // Os itens em sequência: uma seção sem título e sem item (um "##" solto) some ao escrever, e os itens de uma seção sem
        // título passam à seção anterior; nenhum dos dois muda o que a pessoa vê.
        func entries(_ document: ChecklistDocument) -> [String] {
            document.sections.flatMap(\.entries).map { "\($0.isDone ? "x" : " ")|\($0.text)" }
        }
        let first = ChecklistParser.parse(sample.text)
        let second = ChecklistParser.parse(ChecklistParser.format(first))
        #expect(entries(second) == entries(first), "\(sample.name)")
        _ = ChecklistParser.looksLikeChecklist(sample.text)
    }

    @Test("a letra do monograma é um caractere só e o matiz fica entre 0 e 1", arguments: HostileText.all)
    func monogramIsStable(_ sample: HostileText) {
        let letter = LinkMonogram.letter(for: sample.text)
        #expect(letter.count == 1, "\(sample.name)")
        let hue = LinkMonogram.hue(for: sample.text)
        #expect(hue >= 0 && hue < 1, "\(sample.name)")
        #expect(LinkMonogram.hue(for: sample.text) == hue, "\(sample.name)")
    }

    @Test("a junção de edições concorrentes devolve o próprio texto quando nada mudou e nunca perde um lado", arguments: HostileText.all)
    func textMergeKeepsBothSides(_ sample: HostileText) {
        let base = sample.text
        let same = TextMerge.merge(base: base, local: base, remote: base)
        #expect(same.map { sameBytes($0, base) } == true, "\(sample.name)")
        let local = base + "\nlocal"
        let remote = base + "\nremoto"
        let onlyLocal = TextMerge.merge(base: base, local: local, remote: base)
        #expect(onlyLocal.map { sameBytes($0, local) } == true, "\(sample.name)")
        let onlyRemote = TextMerge.merge(base: base, local: base, remote: remote)
        #expect(onlyRemote.map { sameBytes($0, remote) } == true, "\(sample.name)")
        // As duas inserindo no mesmo ponto colidem: o certo é recusar (`nil`), nunca escolher um lado.
        #expect(TextMerge.merge(base: base, local: local, remote: remote) == nil, "\(sample.name)")
    }
}
