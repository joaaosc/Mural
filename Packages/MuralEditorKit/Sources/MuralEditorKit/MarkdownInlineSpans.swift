import Foundation

/// Um trecho com estilo dentro da linha: o marcador de abertura e o de fechamento. Quando o marcador é compartilhado (`***` vale
/// negrito e itálico), cada estilo fica com a parte de dentro que é dele.
nonisolated struct MarkdownInlineSpan: Equatable {
    var open: Range<Int>
    var close: Range<Int>

    var content: Range<Int> { open.upperBound..<close.lowerBound }

    /// O trecho envolve `range` (um cursor nas pontas do conteúdo conta como dentro).
    func encloses(_ range: Range<Int>) -> Bool {
        content.lowerBound <= range.lowerBound && range.upperBound <= content.upperBound
    }
}

nonisolated extension MarkdownSource {
    /// Os trechos do estilo no conteúdo de uma linha. Uma leitura curta do CommonMark: o código em linha fecha com uma sequência de
    /// crases do mesmo tamanho e esconde os outros marcadores; os demais abrem colados ao texto seguinte e fecham colados ao texto
    /// anterior, com o fechamento pareado à abertura mais próxima (`**a *b* c**` dá o itálico dentro do negrito).
    func spans(of style: MarkdownInlineStyle, in range: Range<Int>) -> [MarkdownInlineSpan] {
        let code = codeSpans(in: range)
        if style == .code { return code }
        let (character, width) = style.marker
        let minimum = character == MarkdownUnits.star ? 1 : width
        return delimiterPairs(of: character, minimumLength: minimum, in: range, skipping: code).compactMap { opener, closer in
            let shared = min(opener.count, closer.count)
            switch style {
            case .bold: guard shared >= 2 else { return nil }
            case .italic: guard shared == 1 || shared >= 3 else { return nil }
            case .strikethrough, .highlight, .code: break
            }
            return MarkdownInlineSpan(
                open: (opener.upperBound - width)..<opener.upperBound, close: closer.lowerBound..<(closer.lowerBound + width))
        }
    }

    /// Os trechos de código em linha: cada um com as sequências de crases inteiras como marcador.
    func codeSpans(in range: Range<Int>) -> [MarkdownInlineSpan] {
        var spans: [MarkdownInlineSpan] = []
        var index = range.lowerBound
        while index < range.upperBound {
            guard units[index] == MarkdownUnits.backtick else {
                index += 1
                continue
            }
            let openEnd = runEnd(from: index, of: MarkdownUnits.backtick, limit: range.upperBound)
            let length = openEnd - index
            var search = openEnd
            var closing: Range<Int>?
            while search < range.upperBound {
                guard units[search] == MarkdownUnits.backtick else {
                    search += 1
                    continue
                }
                let end = runEnd(from: search, of: MarkdownUnits.backtick, limit: range.upperBound)
                if end - search == length {
                    closing = search..<end
                    break
                }
                search = end
            }
            if let closing {
                spans.append(MarkdownInlineSpan(open: index..<openEnd, close: closing))
                index = closing.upperBound
            } else {
                index = openEnd
            }
        }
        return spans
    }

    /// As sequências do caractere pareadas (abertura, fechamento), fora dos trechos de código.
    private func delimiterPairs(
        of character: UInt16, minimumLength: Int, in range: Range<Int>, skipping code: [MarkdownInlineSpan]
    ) -> [(Range<Int>, Range<Int>)] {
        var openers: [Range<Int>] = []
        var pairs: [(Range<Int>, Range<Int>)] = []
        var codeIndex = 0
        var index = range.lowerBound
        while index < range.upperBound {
            if codeIndex < code.count, code[codeIndex].open.lowerBound == index {
                index = code[codeIndex].close.upperBound
                codeIndex += 1
                continue
            }
            guard units[index] == character else {
                index += 1
                continue
            }
            let run = index..<runEnd(from: index, of: character, limit: range.upperBound)
            index = run.upperBound
            guard run.count >= minimumLength else { continue }
            let canOpen = run.upperBound < range.upperBound && !MarkdownUnits.isWhitespace(units[run.upperBound])
            let canClose = run.lowerBound > range.lowerBound && !MarkdownUnits.isWhitespace(units[run.lowerBound - 1])
            if canClose, let opener = openers.popLast() {
                pairs.append((opener, run))
            } else if canOpen {
                openers.append(run)
            }
        }
        return pairs
    }
}
