import Foundation
import StretchText
import Testing

@testable import MuralKit

@Suite("Teto da nota na miniatura do cartão")
struct NoteCardPreviewTests {
    /// Quadro de teste de 100 × 130 pt, menor que o do cartão (240 × 240 pt), para a nota longa cortar cedo.
    static let width = 100.0
    static let height = 130.0
    /// Altura que cabe qualquer texto dos testes: serve para contar as linhas de uma nota inteira.
    static let unlimited = 100_000.0

    static func paragraphs(_ count: Int) -> String {
        (0..<count).map { "Parágrafo número \($0) com texto de tamanho razoável para ocupar linhas." }.joined(separator: "\n\n")
    }

    static func measure(
        _ text: String, title: String = "Nota", width: Double = width, height: Double = height
    ) -> NoteCardPreview.Measure {
        NoteCardPreview.measure(text, title: title, width: width, height: height)
    }

    /// Quem escolheu a frase curta de cada bloco dobrado.
    static func sources(of result: FoldResult) -> [Int: SelectionSource] {
        var sources: [Int: SelectionSource] = [:]
        for decision in result.decisions {
            if case .folded(let segment, _, let choice) = decision { sources[segment] = choice.source }
        }
        return sources
    }

    @Test("O título e o filete reservam 32 pontos antes da primeira linha de corpo")
    func titleAndDivider() {
        #expect(Self.measure("Texto", height: 47).hiddenLines == 1)
        #expect(Self.measure("Texto", height: 48).hiddenLines == 0)
        #expect(Self.measure("Texto", title: "", height: 16).hiddenLines == 0)
    }

    @Test("Só uma nota cortada cede espaço ao selo, sem cobrir a última linha")
    func sealSpace() {
        let note = NoteCardPreview.Outline("a\nb\nc\nd", folds: false)
        let full = note.measure(title: "", width: 100, height: 64, metrics: .miniature, reserveSeal: true)
        let cut = note.measure(title: "", width: 100, height: 63, metrics: .miniature, reserveSeal: true)
        #expect(full.visibleLines == 4 && full.hiddenLines == 0)
        #expect(cut.visibleLines == 2 && cut.hiddenLines == 2)
    }

    @Test("Nota curta mostra tudo e não tem selo")
    func shortNoteFitsWithoutSeal() {
        let measure = Self.measure("A visita é na segunda. Medir a parede norte.\n\nUma frase só.")
        #expect(!measure.isCut)
        #expect(measure.hiddenLines == 0)
        #expect(measure.visibleBlocks == 2)
        #expect(measure.headBlocks == measure.totalBlocks)
    }

    @Test("Nota longa corta, conta as linhas que sobram e dobra um bloco a mais")
    func longNoteIsCutAndCounted() {
        let text = Self.paragraphs(40)
        let measure = Self.measure(text)
        let whole = Self.measure(text, height: Self.unlimited)
        #expect(!whole.isCut)
        #expect(measure.isCut)
        #expect(measure.visibleBlocks < measure.totalBlocks)
        #expect(measure.visibleLines > 0)
        // Nenhuma linha se perde nem se repete: o que cabe e o que sobra somam a nota inteira.
        #expect(measure.visibleLines + measure.hiddenLines == whole.visibleLines)
        #expect(measure.headBlocks == measure.visibleBlocks + 1)
    }

    @Test("O teto acompanha o quadro: mais largo ou mais alto deixa menos de fora")
    func ceilingFollowsTheFrame() {
        let text = Self.paragraphs(40)
        let base = Self.measure(text)
        let wider = Self.measure(text, width: 200)
        let taller = Self.measure(text, height: 300)
        #expect(wider.hiddenLines < base.hiddenLines)
        #expect(taller.hiddenLines < base.hiddenLines)
        #expect(taller.visibleBlocks > base.visibleBlocks)
    }

    @Test("O número de linhas é proporcional à largura")
    func linesAreProportionalToWidth() {
        let text = String(repeating: "palavra ", count: 150)
        let narrow = Self.measure(text, width: 100, height: Self.unlimited).visibleLines
        let wide = Self.measure(text, width: 200, height: Self.unlimited).visibleLines
        // O dobro da largura cabe o dobro de caracteres por linha; a diferença é só o arredondamento da última linha.
        #expect(abs(narrow - 2 * wide) <= 2)
    }

    @Test("Imagem conta como um bloco de altura fixa")
    func imageIsAFixedHeightBlock() {
        let text = "![](a.png)\n\nTexto depois."
        // Título (21 + 11) + imagem (96) + espaço entre blocos (5) + uma linha de corpo (16) = 149 pt: cabe em 150, não em 130.
        let fits = Self.measure(text, height: 150)
        #expect(fits.totalBlocks == 2)
        #expect(fits.visibleBlocks == 2)
        #expect(!fits.isCut)
        // A imagem ocupa as linhas da altura fixa, não uma só.
        #expect(fits.visibleLines > 5)

        let tight = Self.measure(text, height: 40)
        #expect(tight.isCut)
        #expect(tight.hiddenLines > 0)
    }

    @Test("A altura da imagem acompanha a fração do título, com piso")
    func imageHeightFollowsTitleFraction() {
        func lines(_ title: String) -> Int {
            Self.measure("![](a.png\(title))", height: Self.unlimited).visibleLines
        }
        let full = lines("")
        let half = lines(" \"50%\"")
        let small = lines(" \"20%\"")
        #expect(half < full)
        #expect(small >= 2)
        #expect(small <= half)
        // Título que não é de tamanho vale a largura toda.
        #expect(lines(" \"foto\"") == full)
    }

    @Test("Texto vazio ou só de espaços não tem blocos nem selo")
    func emptyText() {
        for text in ["", "  \n \n\t\n"] {
            let measure = Self.measure(text)
            #expect(measure.totalBlocks == 0)
            #expect(measure.headBlocks == 0)
            #expect(measure.visibleLines == 0)
            #expect(!measure.isCut)
        }
    }

    @Test("Quadro sem altura útil esconde tudo, sem quebrar")
    func frameWithoutRoom() {
        let measure = Self.measure("Uma frase.", height: 5)
        #expect(measure.visibleBlocks == 0)
        #expect(measure.isCut)
        #expect(measure.headBlocks == 1)
        #expect(Self.measure("Uma frase.", width: 0, height: 0).isCut)
    }

    @Test("Parágrafo de duas frases conta só a primeira: a miniatura mostra a forma curta")
    func foldedParagraphCountsFirstSentence() {
        let long =
            "Primeira frase curta. "
            + String(repeating: "Segunda frase bem mais longa que ocupa várias linhas do cartão. ", count: 6)
        let single = Self.measure("Primeira frase curta.", height: Self.unlimited)
        let folded = Self.measure(long, height: Self.unlimited)
        #expect(folded.visibleLines == single.visibleLines)
    }

    @Test("O título reserva espaço: dois títulos longos deixam menos linhas para o corpo")
    func titleTakesRoom() {
        let text = Self.paragraphs(40)
        let none = Self.measure(text, title: "")
        let oneLine = Self.measure(text, title: "Nota")
        let twoLines = Self.measure(text, title: String(repeating: "Título muito longo ", count: 4))
        #expect(none.visibleLines > oneLine.visibleLines)
        #expect(oneLine.visibleLines > twoLines.visibleLines)
    }

    @Test("Sem a dobra, cada quebra de linha começa uma linha, o parágrafo conta inteiro e o selo conta o que sobra")
    func unfoldedParagraphKeepsLineBreaks() {
        let outline = NoteCardPreview.Outline("a\nb\nc", folds: false)
        let whole = outline.measure(title: "", width: Self.width, height: Self.unlimited, metrics: .miniature)
        #expect(whole.visibleLines == 3)
        #expect(whole.hiddenLines == 0)
        // Um quadro com lugar para uma linha de corpo (16 pt) deixa as outras duas para o selo "+2 linhas".
        let one = outline.measure(title: "", width: Self.width, height: 16, metrics: .miniature)
        #expect(one.visibleLines == 1)
        #expect(one.hiddenLines == 2)
        // Com a dobra, nada muda: as três linhas viram uma corrida só.
        let folded = NoteCardPreview.Outline("a\nb\nc").measure(title: "", width: Self.width, height: Self.unlimited, metrics: .miniature)
        #expect(folded.visibleLines == 1)

        // O parágrafo de duas frases conta todos os caracteres sem a dobra, e só a primeira frase com ela.
        let long =
            "Primeira frase curta. "
            + String(repeating: "Segunda frase bem mais longa que ocupa várias linhas do cartão. ", count: 6)
        let shortForm = NoteCardPreview.Outline(long).measure(title: "", width: Self.width, height: Self.unlimited, metrics: .miniature)
        let entire = NoteCardPreview.Outline(long, folds: false)
            .measure(title: "", width: Self.width, height: Self.unlimited, metrics: .miniature)
        #expect(entire.visibleLines > shortForm.visibleLines)
    }

    @Test("Sem a dobra, o começo de uma nota longa vai todo à vista")
    func headWithoutFoldIsUnfolded() {
        let text = "Um bloco. Com duas frases.\n\nOutro bloco. Também duas."
        let head = NoteCardPreview.Outline(text, folds: false).head(of: text, blocks: 1)
        let result = NoteCardPreview.foldHead(head, keySentences: nil, recordMatchesFullText: false, folds: false)
        #expect(result.document.stretchIDs.isEmpty)
        #expect(result.document.expandedText == head)
    }

    @Test("Títulos, itens de lista, cercas de código e quebras CRLF são lidos como blocos")
    func blockKinds() {
        let text = "# Título\n\nTexto aqui. E outro.\n- um\n- dois\n```\ncodigo\n\nmais\n```\r\nfim\r\n"
        let kinds = NoteCardPreview.Outline(text).blocks.map(\.kind)
        #expect(kinds == [.heading, .paragraph, .listItem, .listItem, .code, .code, .code, .paragraph])
    }

    @Test("O começo a dobrar termina no fim do último bloco")
    func headEndsAtBlockBoundary() {
        let text = "um\n\ndois\n\ntrês"
        let outline = NoteCardPreview.Outline(text)
        #expect(outline.head(of: text, blocks: 2) == "um\n\ndois")
        #expect(outline.head(of: text, blocks: 1) == "um")
        #expect(outline.head(of: text, blocks: 3) == text)
        #expect(outline.head(of: text, blocks: 0).isEmpty)
    }

    @Test("A dobra do começo mantém a frase do modelo dos blocos que ele tem e deixa o último na primeira frase")
    func headFoldKeepsModelChoices() {
        let text = """
            A visita é na segunda. Medir a parede norte.

            Segundo bloco aqui. Com outra frase.

            Terceiro bloco. Mais uma frase.
            """
        let choice = { (segment: Int) in
            SentenceChoice(sentenceID: SentenceID(segment: segment, index: 1), source: .model)
        }
        let record = KeySentenceRecord(source: text, choices: [0: choice(0), 2: choice(2), 4: choice(4)])
        #expect(record.matches(text))

        let outline = NoteCardPreview.Outline(text)
        let head = outline.head(of: text, blocks: 2)
        let result = NoteCardPreview.foldHead(head, keySentences: record, recordMatchesFullText: true)
        let sources = Self.sources(of: result)
        // O primeiro bloco usa a escolha guardada; o segundo, que pode ter sido cortado, a primeira frase.
        #expect(sources[0] == .model)
        #expect(sources[2] == .firstSentence)
        #expect(sources[4] == nil)
        #expect(result.segmentation.segments.count == 3)
    }

    @Test("Sem frases válidas para o texto inteiro, o começo dobra pela primeira frase")
    func headFoldWithoutValidRecord() {
        let text = "Um bloco. Com duas frases.\n\nOutro bloco. Também duas."
        let record = KeySentenceRecord(
            source: text,
            choices: [0: SentenceChoice(sentenceID: SentenceID(segment: 0, index: 1), source: .model)])
        let head = NoteCardPreview.Outline(text).head(of: text, blocks: 1)

        let ignored = NoteCardPreview.foldHead(head, keySentences: record, recordMatchesFullText: false)
        #expect(Self.sources(of: ignored)[0] == .firstSentence)
        let without = NoteCardPreview.foldHead(head, keySentences: nil, recordMatchesFullText: false)
        #expect(Self.sources(of: without)[0] == .firstSentence)
    }
}
