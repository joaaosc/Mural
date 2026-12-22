import Foundation
import StretchText

/// Quanto de uma nota cabe na miniatura do cartão, estimado só pelo texto.
///
/// A miniatura tem o quadro que o layout dá ao cartão (240 × 240 pt no mural), e uma nota longa não pode vazar dele nem obrigar
/// o app a montar o Markdown inteiro só para recortar o excesso. `measure` diz quantos blocos aparecem no quadro e quantas linhas
/// ficam de fora; o cartão dobra só o começo do texto (`Measure.headBlocks`) e mostra o selo "+N linhas".
///
/// É UMA ESTIMATIVA. Nenhuma fonte é medida: a altura da linha e a largura média de um caractere vêm de `Metrics`, calibradas
/// no desenho real da miniatura, e a quebra de linha não conhece hifenização nem kerning. O erro esperado é de uma ou duas
/// linhas por quadro. O recorte de verdade continua sendo do quadro (`clipped`); aqui só se decide o quanto vale dobrar e o que
/// o selo diz. A miniatura mostra a forma curta dos parágrafos (`NoteFolding`), por isso um parágrafo de duas frases ou mais
/// conta só a primeira frase; com a dobra desligada, conta o parágrafo inteiro, uma linha nova a cada quebra de linha.
public enum NoteCardPreview {
    /// Linha de 14 pt e dois pontos de margem em cima e embaixo.
    public static let sealHeight = 18.0

    /// As medidas fixas da miniatura, em pontos. Fontes e espaços não acompanham o zoom nem o tamanho do texto do sistema.
    struct Metrics: Sendable, Equatable {
        /// Altura de uma linha do título e largura média de um caractere dele, com a quebra de linha já descontada.
        var titleLineHeight: Double
        var titleCharacterWidth: Double
        var titleMaximumLines: Int
        /// Espaço entre o título e o corpo (espaços e filete).
        var titleSpacing: Double
        var bodyLineHeight: Double
        var bodyCharacterWidth: Double
        var headingLineHeight: Double
        var headingCharacterWidth: Double
        /// Espaço entre blocos, e entre dois itens de lista seguidos (um terço, como no estilo da miniatura).
        var blockSpacing: Double
        var listItemSpacing: Double
        /// Largura que a lista perde com o recuo e o marcador.
        var listIndent: Double
        /// Altura de um bloco de imagem `![](…)` na largura inteira; a proporção real não está no texto, então é fixa e só
        /// encolhe com a fração do título (`"50%"`), nunca abaixo de `minimumImageHeight`.
        var imageHeight: Double
        /// Piso da altura da imagem encolhida: abaixo disso a miniatura deixa de ser legível.
        var minimumImageHeight: Double = 28

        /// Linhas medidas no PaperCard com título serifado de 17 pt, corpo de 13 e subtítulos de 14.
        /// O filete de 1 pt e os dois espaços de 5 pt separam título e corpo.
        static let miniature = Metrics(
            titleLineHeight: 21, titleCharacterWidth: 9.5, titleMaximumLines: 2, titleSpacing: 11,
            bodyLineHeight: 16, bodyCharacterWidth: 7.1,
            headingLineHeight: 17, headingCharacterWidth: 8,
            blockSpacing: 5, listItemSpacing: 2, listIndent: 16, imageHeight: 96)
    }

    /// O resultado da estimativa para um quadro.
    public struct Measure: Sendable, Equatable {
        /// Blocos que aparecem no quadro, ao menos em parte.
        public let visibleBlocks: Int
        /// Linhas de corpo que cabem. Uma imagem conta as linhas que ocupa.
        public let visibleLines: Int
        /// Linhas que ficam de fora: o resto do bloco cortado e todos os blocos depois dele.
        public let hiddenLines: Int
        /// Blocos do texto inteiro.
        public let totalBlocks: Int
        /// Quantos blocos dobrar: os visíveis e mais um de folga, para um erro da estimativa não deixar vazio no quadro.
        public let headBlocks: Int

        /// `true` quando o texto não cabe no quadro: é aí que entram o degradê e o selo.
        public var isCut: Bool { hiddenLines > 0 }
    }

    /// A dobra que o cartão desenha e quantas linhas ficaram de fora dela.
    public struct Folded: Sendable, Equatable {
        public let fold: FoldResult
        public let hiddenLines: Int

        public init(fold: FoldResult, hiddenLines: Int) {
            self.fold = fold
            self.hiddenLines = hiddenLines
        }

        public var isCut: Bool { hiddenLines > 0 }
    }

    /// Estima quanto de `text` cabe num quadro de `width` × `height` pt, já descontado o respiro do papel. `title` reserva o
    /// lugar do título do cartão.
    static func measure(
        _ text: String, title: String = "", width: Double, height: Double, metrics: Metrics = .miniature
    ) -> Measure {
        Outline(text).measure(title: title, width: width, height: height, metrics: metrics)
    }

    /// Linhas do título no cartão (0 sem título, no máximo `titleMaximumLines`).
    static func titleLines(of title: String, width: Double, metrics: Metrics) -> Int {
        let count = title.unicodeScalars.count
        guard count > 0 else { return 0 }
        let perLine = max(1, Int((width / metrics.titleCharacterWidth).rounded(.down)))
        return min(metrics.titleMaximumLines, (count + perLine - 1) / perLine)
    }

    /// Dobra só o começo de uma nota longa, reaproveitando as frases curtas guardadas para o texto inteiro. Com `folds` falso, o
    /// começo vai todo à vista (`NoteFolding.unfolded`).
    ///
    /// `recordMatchesFullText` diz se `record` vale para o texto inteiro: o hash dele é do texto todo, então não se confere
    /// contra o começo. O começo termina numa quebra de bloco, e os blocos dele são os primeiros do texto inteiro com a mesma
    /// numeração; por isso valem as escolhas dos blocos que ele tem. O último bloco com conteúdo pode ter sido cortado, então
    /// ele não usa a escolha guardada e mostra a primeira frase (é o bloco de folga, quase sempre fora do quadro). Qualquer
    /// escolha que não caiba no começo cai na primeira frase de todos.
    static func foldHead(
        _ head: String, keySentences record: KeySentenceRecord?, recordMatchesFullText: Bool, folds: Bool = true
    ) -> FoldResult {
        guard folds else { return NoteFolding.unfolded(head) }
        let segmentation = TextSegmenter.segment(head)
        guard let record, recordMatchesFullText,
            let lastContent = segmentation.segments.lastIndex(where: { $0.kind != .blank })
        else { return StretchFolder.foldWithFirstSentence(segmentation) }
        var choices = record.choices.filter { $0.key < lastContent }
        let failures = record.failures.filter { $0.key < lastContent }
        let last = segmentation.segments[lastContent]
        if last.isFoldable, let first = last.sentences.first {
            choices[lastContent] = SentenceChoice(sentenceID: first.id, source: .firstSentence)
        }
        return (try? StretchFolder.fold(segmentation, choices: choices, failures: failures))
            ?? StretchFolder.foldWithFirstSentence(segmentation)
    }
}

// MARK: - Blocos do texto

extension NoteCardPreview {
    /// Os blocos de uma nota, lidos de uma vez e sem depender da largura: serve a qualquer quadro. Guardá-los por texto evita
    /// reler a nota a cada medida. É uma leitura leve por linha (título, item de lista, imagem, cerca de código, parágrafo), e
    /// não a segmentação do StretchText, que custa o texto inteiro.
    struct Outline: Sendable, Equatable {
        enum Kind: Sendable, Equatable {
            case paragraph, heading, listItem, image
            /// Linha de código ou de tabela: cada uma ocupa a sua linha.
            case code
        }

        struct Block: Sendable, Equatable {
            let kind: Kind
            /// Caracteres desenhados na miniatura. Com a dobra, no parágrafo dobrável são só os da primeira frase.
            let characters: Int
            /// Fim do bloco no texto, em bytes UTF-8 e sem a quebra de linha.
            let endOffset: Int
            /// Sem a dobra, os caracteres de cada linha do parágrafo: o Buvard mostra a quebra de linha, então cada uma começa uma
            /// linha nova. Vazio com a dobra, em que o parágrafo é uma linha corrida só.
            var lines: [Int] = []
        }

        let blocks: [Block]

        /// - Parameter folds: `false` lê os parágrafos inteiros, como a miniatura os mostra com a dobra desligada.
        init(_ text: String, folds: Bool = true) {
            var text = text
            var builder = Builder(folds: folds)
            text.withUTF8 { bytes in
                var lineStart = 0
                while lineStart < bytes.count {
                    var lineEnd = lineStart
                    while lineEnd < bytes.count, bytes[lineEnd] != 0x0A, bytes[lineEnd] != 0x0D { lineEnd += 1 }
                    builder.read(bytes, from: lineStart, to: lineEnd)
                    // `\r\n` é uma quebra só.
                    var next = lineEnd
                    if next < bytes.count {
                        next += bytes[next] == 0x0D && next + 1 < bytes.count && bytes[next + 1] == 0x0A ? 2 : 1
                    }
                    lineStart = next
                }
            }
            builder.endParagraph()
            blocks = builder.blocks
        }

        /// O começo de `text` até o fim do bloco de número `blocks - 1`. `text` é o mesmo de onde o contorno saiu.
        func head(of text: String, blocks count: Int) -> String {
            guard count > 0, count < blocks.count else { return count <= 0 ? "" : text }
            return String(decoding: text.utf8.prefix(blocks[count - 1].endOffset), as: UTF8.self)
        }

        func measure(title: String, width: Double, height: Double, metrics: Metrics, reserveSeal: Bool = false) -> Measure {
            let width = max(width, 0)
            var capacity = max(height, 0)
            let titleLines = NoteCardPreview.titleLines(of: title, width: width, metrics: metrics)
            if titleLines > 0 { capacity -= Double(titleLines) * metrics.titleLineHeight + metrics.titleSpacing }

            var used = 0.0
            var visibleBlocks = 0
            var visibleLines = 0
            var hiddenLines = 0
            var previous: Kind?
            for (index, block) in blocks.enumerated() {
                let (lines, lineHeight) = Self.geometry(of: block, width: width, metrics: metrics)
                let gap = previous.map { Self.gap(from: $0, to: block.kind, metrics: metrics) } ?? 0
                let room = capacity - used - gap
                let fitting = room >= lineHeight ? min(lines, Int((room / lineHeight).rounded(.down))) : 0
                guard fitting == lines else {
                    // Só o início é medido de novo. O restante da nota é contado uma vez.
                    if reserveSeal {
                        return measure(title: title, width: width, height: height - NoteCardPreview.sealHeight, metrics: metrics)
                    }
                    visibleBlocks = index + (fitting > 0 ? 1 : 0)
                    visibleLines += fitting
                    hiddenLines = lines - fitting
                    for later in blocks[(index + 1)...] {
                        hiddenLines += Self.geometry(of: later, width: width, metrics: metrics).lines
                    }
                    break
                }
                used += gap + Double(lines) * lineHeight
                visibleLines += lines
                visibleBlocks = index + 1
                previous = block.kind
            }
            return Measure(
                visibleBlocks: visibleBlocks, visibleLines: visibleLines, hiddenLines: hiddenLines,
                totalBlocks: blocks.count, headBlocks: min(blocks.count, visibleBlocks + 1))
        }

        /// Linhas que o bloco ocupa na largura dada e a altura de cada uma.
        private static func geometry(of block: Block, width: Double, metrics: Metrics) -> (lines: Int, lineHeight: Double) {
            switch block.kind {
            case .image:
                // `characters` carrega, no bloco de imagem, a porcentagem de largura.
                (imageLines(percent: block.characters, metrics: metrics), metrics.bodyLineHeight)
            case .heading:
                (wrap(block.characters, width: width, characterWidth: metrics.headingCharacterWidth), metrics.headingLineHeight)
            case .listItem:
                (
                    wrap(block.characters, width: width - metrics.listIndent, characterWidth: metrics.bodyCharacterWidth),
                    metrics.bodyLineHeight
                )
            case .paragraph where !block.lines.isEmpty:
                // Sem a dobra, cada linha do parágrafo quebra sozinha.
                (
                    block.lines.reduce(0) { $0 + wrap($1, width: width, characterWidth: metrics.bodyCharacterWidth) },
                    metrics.bodyLineHeight
                )
            case .paragraph, .code:
                (wrap(block.characters, width: width, characterWidth: metrics.bodyCharacterWidth), metrics.bodyLineHeight)
            }
        }

        private static func imageLines(percent: Int, metrics: Metrics) -> Int {
            let height = max(metrics.minimumImageHeight, metrics.imageHeight * Double(percent) / 100)
            return Int((height / metrics.bodyLineHeight).rounded(.up))
        }

        private static func wrap(_ characters: Int, width: Double, characterWidth: Double) -> Int {
            let perLine = max(1, Int((width / characterWidth).rounded(.down)))
            return max(1, (characters + perLine - 1) / perLine)
        }

        private static func gap(from previous: Kind, to next: Kind, metrics: Metrics) -> Double {
            previous == .listItem && next == .listItem ? metrics.listItemSpacing : metrics.blockSpacing
        }
    }
}

// MARK: - Leitura por linha

extension NoteCardPreview.Outline {
    /// Lê o texto linha a linha e junta as linhas seguidas de um parágrafo.
    fileprivate struct Builder {
        var blocks: [Block] = []
        private var paragraph: Paragraph
        private var inFence = false

        init(folds: Bool) {
            paragraph = Paragraph(folds: folds)
        }

        mutating func read(_ bytes: UnsafeBufferPointer<UInt8>, from lineStart: Int, to lineEnd: Int) {
            var start = lineStart
            while start < lineEnd, bytes[start] == 0x20 || bytes[start] == 0x09 { start += 1 }
            guard start < lineEnd else {
                // Linha em branco: separa parágrafos, mas dentro de uma cerca de código ocupa a sua linha.
                if inFence {
                    blocks.append(Block(kind: .code, characters: 0, endOffset: lineEnd))
                } else {
                    endParagraph()
                }
                return
            }
            let first = bytes[start]
            // Os delimitadores da cerca não ocupam linha; o que está entre eles ocupa uma por linha.
            if first == 0x60, start + 2 < lineEnd, bytes[start + 1] == 0x60, bytes[start + 2] == 0x60 {
                endParagraph()
                inFence.toggle()
                return
            }
            if inFence || first == 0x7C {
                endParagraph()
                blocks.append(Block(kind: .code, characters: Self.scalars(bytes, start, lineEnd), endOffset: lineEnd))
                return
            }
            if first == 0x23, let textStart = Self.headingTextStart(bytes, start, lineEnd) {
                endParagraph()
                blocks.append(Block(kind: .heading, characters: Self.scalars(bytes, textStart, lineEnd), endOffset: lineEnd))
                return
            }
            if let textStart = Self.listTextStart(bytes, start, lineEnd) {
                endParagraph()
                blocks.append(Block(kind: .listItem, characters: Self.scalars(bytes, textStart, lineEnd), endOffset: lineEnd))
                return
            }
            if first == 0x21,
                let image = MarkdownImage.parse(
                    String(decoding: UnsafeBufferPointer(rebasing: bytes[lineStart..<lineEnd]), as: UTF8.self))
            {
                endParagraph()
                let percent = Int((NoteImageMarkup.sizeFraction(of: image) * 100).rounded())
                blocks.append(Block(kind: .image, characters: percent, endOffset: lineEnd))
                return
            }
            paragraph.add(bytes, from: start, to: lineEnd)
        }

        mutating func endParagraph() {
            if let block = paragraph.finish() { blocks.append(block) }
        }

        /// Caracteres (escalares Unicode) de `bytes[start..<end]`: os bytes que não são de continuação.
        private static func scalars(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> Int {
            var count = 0
            for index in start..<end where bytes[index] & 0xC0 != 0x80 { count += 1 }
            return count
        }

        /// Onde começa o texto de um título `#`…`######`, ou `nil` se a linha não é um.
        private static func headingTextStart(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> Int? {
            var index = start
            while index < end, bytes[index] == 0x23 { index += 1 }
            guard index - start <= 6, index == end || bytes[index] == 0x20 || bytes[index] == 0x09 else { return nil }
            return index
        }

        /// Onde começa o texto de um item (`-`, `*`, `+`, `1.` ou `1)` seguido de espaço), ou `nil`.
        private static func listTextStart(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> Int? {
            var index = start
            if bytes[index] == 0x2D || bytes[index] == 0x2A || bytes[index] == 0x2B {
                index += 1
            } else {
                while index < end, bytes[index] >= 0x30, bytes[index] <= 0x39 { index += 1 }
                guard index > start, index - start <= 9, index < end, bytes[index] == 0x2E || bytes[index] == 0x29 else {
                    return nil
                }
                index += 1
            }
            guard index < end, bytes[index] == 0x20 || bytes[index] == 0x09 else { return nil }
            return index + 1
        }
    }

    /// Um parágrafo em leitura: conta os caracteres e acha o fim da primeira frase (pontuação, espaço e mais texto), que é o
    /// que a miniatura mostra quando o parágrafo tem duas frases ou mais. Sem a dobra, guarda os caracteres de cada linha.
    fileprivate struct Paragraph {
        /// Com a dobra, a miniatura mostra a primeira frase numa linha corrida; sem ela, o parágrafo inteiro, quebra por quebra.
        let folds: Bool
        private var characters = 0
        private var sentenceEnd: Int?
        /// Caracteres até o fim de uma pontuação final de frase que ainda pode ser o fim da primeira frase.
        private var punctuationEnd: Int?
        private var afterSpace = false
        private var endOffset = 0
        private var isEmpty = true
        /// Sem a dobra: os caracteres das linhas já lidas e onde começou a linha atual.
        private var lines: [Int] = []
        private var lineStart = 0

        init(folds: Bool) {
            self.folds = folds
        }

        mutating func add(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int, to end: Int) {
            if !isEmpty {
                if folds {
                    // A quebra de linha dentro do parágrafo vira um espaço.
                    feed(0x20)
                } else {
                    lines.append(characters - lineStart)
                    lineStart = characters
                }
            }
            isEmpty = false
            for index in start..<end { feed(bytes[index]) }
            endOffset = end
        }

        mutating func finish() -> NoteCardPreview.Outline.Block? {
            guard !isEmpty else { return nil }
            let block =
                folds
                ? NoteCardPreview.Outline.Block(kind: .paragraph, characters: sentenceEnd ?? characters, endOffset: endOffset)
                : NoteCardPreview.Outline.Block(
                    kind: .paragraph, characters: characters, endOffset: endOffset, lines: lines + [characters - lineStart])
            self = Paragraph(folds: folds)
            return block
        }

        private mutating func feed(_ byte: UInt8) {
            let startsScalar = byte & 0xC0 != 0x80
            if byte == 0x20 || byte == 0x09 {
                if punctuationEnd != nil { afterSpace = true }
            } else {
                if afterSpace, sentenceEnd == nil { sentenceEnd = punctuationEnd }
                afterSpace = false
                if byte == 0x2E || byte == 0x21 || byte == 0x3F {
                    punctuationEnd = characters + 1
                } else if startsScalar {
                    punctuationEnd = nil
                }
            }
            if startsScalar { characters += 1 }
        }
    }
}
