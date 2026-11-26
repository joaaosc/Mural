import Foundation
import OSLog
import StretchText

/// As unidades UTF-16 dos caracteres que a formatação procura. São todos ASCII: cortar o texto num deles, ou numa ponta da seleção
/// (que o campo de texto sempre põe entre caracteres), nunca parte um emoji nem um acento.
nonisolated enum MarkdownUnits {
    static let newline: UInt16 = 0x0A
    static let carriageReturn: UInt16 = 0x0D
    static let space: UInt16 = 0x20
    static let tab: UInt16 = 0x09
    static let exclamation: UInt16 = 0x21
    static let hash: UInt16 = 0x23
    static let closeParen: UInt16 = 0x29
    static let star: UInt16 = 0x2A
    static let plus: UInt16 = 0x2B
    static let dash: UInt16 = 0x2D
    static let dot: UInt16 = 0x2E
    static let equals: UInt16 = 0x3D
    static let greaterThan: UInt16 = 0x3E
    static let openBracket: UInt16 = 0x5B
    static let closeBracket: UInt16 = 0x5D
    static let backtick: UInt16 = 0x60
    static let tilde: UInt16 = 0x7E

    /// Espaço ou tabulação dentro da linha.
    static func isBlank(_ unit: UInt16) -> Bool { unit == space || unit == tab }

    /// Qualquer espaço, quebra de linha ou espaço sem quebra.
    static func isWhitespace(_ unit: UInt16) -> Bool {
        isBlank(unit) || unit == newline || unit == carriageReturn || unit == 0xA0
    }

    static func isDigit(_ unit: UInt16) -> Bool { unit >= 0x30 && unit <= 0x39 }

    static func of(_ string: String) -> [UInt16] { Array(string.utf16) }
}

/// Uma linha do Markdown: onde começa e termina (sem a quebra), o recuo, o marcador de bloco (título, citação, item de lista) e onde
/// o conteúdo começa.
nonisolated struct MarkdownLine: Equatable {
    enum Kind: Equatable {
        case plain
        case heading(Int)
        case quote
        case bullet(UInt16)
        case task(UInt16, checked: Bool)
        case ordered(Int, delimiter: UInt16)
    }

    var start: Int
    var end: Int
    var indentEnd: Int
    /// Onde o conteúdo começa, depois do recuo, do marcador e do espaço que o segue.
    var markerEnd: Int
    var kind: Kind
    /// Só espaços (ou nada).
    var isBlank: Bool

    var isList: Bool {
        switch kind {
        case .bullet, .task, .ordered: true
        case .plain, .heading, .quote: false
        }
    }

    var indentWidth: Int { indentEnd - start }

    /// Só o marcador, sem nada escrito depois dele (um item de lista vazio, uma citação vazia).
    func hasEmptyContent(in units: [UInt16]) -> Bool {
        units[markerEnd..<end].allSatisfy(MarkdownUnits.isBlank)
    }
}

/// Um bloco de código cercado: a linha da cerca de abertura e a de fechamento (`nil` quando ele vai até o fim do texto).
nonisolated struct MarkdownFence: Equatable {
    var open: Int
    var close: Int?
    var lastLine: Int

    var lines: ClosedRange<Int> { open...lastLine }
}

/// O texto lido em linhas, uma vez por ação: as linhas com o marcador de cada uma e os blocos de código cercados.
nonisolated struct MarkdownSource {
    let units: [UInt16]
    let lines: [MarkdownLine]
    let fences: [MarkdownFence]
    /// Para cada linha, o índice do bloco cercado em `fences` a que ela pertence (cercas incluídas).
    private let fenceOfLine: [Int?]

    init(_ text: String) {
        self.init(units: MarkdownUnits.of(text))
    }

    init(units: [UInt16]) {
        self.units = units
        let lines = Self.split(units)
        self.lines = lines
        let fences = Self.fences(in: lines, units: units)
        self.fences = fences
        var owner = [Int?](repeating: nil, count: lines.count)
        for (index, fence) in fences.enumerated() {
            for line in fence.lines { owner[line] = index }
        }
        fenceOfLine = owner
    }

    var text: String { String(decoding: units, as: UTF16.self) }

    /// A seleção dentro do texto.
    func clamp(_ selection: Range<Int>) -> Range<Int> {
        let lower = min(max(selection.lowerBound, 0), units.count)
        let upper = min(max(selection.upperBound, lower), units.count)
        return lower..<upper
    }

    /// A linha em que a posição cai (a do fim de uma linha é dela).
    func lineIndex(containing position: Int) -> Int {
        var low = 0
        var high = lines.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if lines[middle].start <= position { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// As linhas que a seleção toca. Uma seleção que termina no começo de uma linha (a linha de cima selecionada inteira, com a
    /// quebra) não leva a de baixo.
    func affectedLines(_ selection: Range<Int>) -> ClosedRange<Int> {
        let first = lineIndex(containing: selection.lowerBound)
        var last = lineIndex(containing: selection.upperBound)
        if !selection.isEmpty, last > first, selection.upperBound == lines[last].start { last -= 1 }
        return first...last
    }

    /// O bloco cercado a que a linha pertence.
    func fence(ofLine index: Int) -> MarkdownFence? {
        fenceOfLine[index].map { fences[$0] }
    }

    /// Uma linha que é só uma imagem ou um cartão embutido (`![…](…)`): nunca ganha marcador nem ênfase, que a quebrariam.
    func isProtected(_ index: Int) -> Bool {
        let line = lines[index]
        guard line.indentEnd < line.end, units[line.indentEnd] == MarkdownUnits.exclamation else { return false }
        return MarkdownImage.parse(Substring(string(line.start..<line.end))) != nil
    }

    func string(_ range: Range<Int>) -> String {
        String(decoding: units[range], as: UTF16.self)
    }

    /// Onde termina a sequência de `character` que começa em `position`, sem passar de `limit`.
    func runEnd(from position: Int, of character: UInt16, limit: Int) -> Int {
        var end = position
        while end < limit, units[end] == character { end += 1 }
        return end
    }

    // MARK: Leitura

    private static func split(_ units: [UInt16]) -> [MarkdownLine] {
        var lines: [MarkdownLine] = []
        var start = 0
        while true {
            var end = start
            while end < units.count, units[end] != MarkdownUnits.newline, units[end] != MarkdownUnits.carriageReturn { end += 1 }
            lines.append(parseLine(units, start: start, end: end))
            guard end < units.count else { break }
            var next = end + 1
            if units[end] == MarkdownUnits.carriageReturn, next < units.count, units[next] == MarkdownUnits.newline { next += 1 }
            start = next
        }
        return lines
    }

    private static func parseLine(_ units: [UInt16], start: Int, end: Int) -> MarkdownLine {
        var index = start
        while index < end, MarkdownUnits.isBlank(units[index]) { index += 1 }
        var line = MarkdownLine(start: start, end: end, indentEnd: index, markerEnd: index, kind: .plain, isBlank: index == end)
        guard index < end else { return line }
        func skipSpaces(_ position: Int) -> Int {
            var position = position
            while position < end, units[position] == MarkdownUnits.space { position += 1 }
            return position
        }
        let first = units[index]
        switch first {
        case MarkdownUnits.hash:
            let runEnd = index + units[index..<end].prefix { $0 == MarkdownUnits.hash }.count
            let level = runEnd - index
            if level <= 6, runEnd == end || units[runEnd] == MarkdownUnits.space {
                line.kind = .heading(level)
                line.markerEnd = skipSpaces(runEnd)
            }
        case MarkdownUnits.greaterThan:
            line.kind = .quote
            line.markerEnd = index + 1 < end && units[index + 1] == MarkdownUnits.space ? index + 2 : index + 1
        case MarkdownUnits.dash, MarkdownUnits.star, MarkdownUnits.plus:
            guard index + 1 < end, units[index + 1] == MarkdownUnits.space else { break }
            let box = index + 2
            if box + 2 < end, units[box] == MarkdownUnits.openBracket, units[box + 2] == MarkdownUnits.closeBracket,
                [MarkdownUnits.space, 0x78, 0x58].contains(units[box + 1]),
                box + 3 == end || units[box + 3] == MarkdownUnits.space
            {
                line.kind = .task(first, checked: units[box + 1] != MarkdownUnits.space)
                line.markerEnd = min(box + 4, end)
            } else {
                line.kind = .bullet(first)
                line.markerEnd = box
            }
        default:
            guard MarkdownUnits.isDigit(first) else { break }
            let digitsEnd = index + units[index..<end].prefix(while: MarkdownUnits.isDigit).count
            guard digitsEnd - index <= 9, digitsEnd < end,
                units[digitsEnd] == MarkdownUnits.dot || units[digitsEnd] == MarkdownUnits.closeParen,
                digitsEnd + 1 == end || units[digitsEnd + 1] == MarkdownUnits.space,
                let number = Int(String(decoding: units[index..<digitsEnd], as: UTF16.self))
            else { break }
            line.kind = .ordered(number, delimiter: units[digitsEnd])
            line.markerEnd = min(digitsEnd + 2, end)
        }
        return line
    }

    /// Os blocos cercados por três ou mais crases (ou tis), como no CommonMark: fecha com uma cerca do mesmo caractere, ao menos do
    /// mesmo tamanho e sem mais nada na linha; sem fechamento, o bloco vai até o fim.
    private static func fences(in lines: [MarkdownLine], units: [UInt16]) -> [MarkdownFence] {
        var fences: [MarkdownFence] = []
        var open: (line: Int, character: UInt16, length: Int)?
        for (index, line) in lines.enumerated() {
            guard line.indentWidth <= 3, line.indentEnd < line.end else { continue }
            let character = units[line.indentEnd]
            guard character == MarkdownUnits.backtick || character == MarkdownUnits.tilde else { continue }
            let runEnd = line.indentEnd + units[line.indentEnd..<line.end].prefix { $0 == character }.count
            let length = runEnd - line.indentEnd
            guard length >= 3 else { continue }
            if let current = open {
                if character == current.character, length >= current.length,
                    units[runEnd..<line.end].allSatisfy(MarkdownUnits.isBlank)
                {
                    fences.append(MarkdownFence(open: current.line, close: index, lastLine: index))
                    open = nil
                }
            } else {
                open = (index, character, length)
            }
        }
        if let current = open { fences.append(MarkdownFence(open: current.line, close: nil, lastLine: lines.count - 1)) }
        return fences
    }
}

/// As trocas de uma ação, todas em posições do texto de antes e sem se sobrepor: aplicadas de trás para a frente, e com o mapa de
/// cada posição antiga para a nova (para levar a seleção junto).
nonisolated struct MarkdownEdits {
    private static let logger = Logger(subsystem: "com.joaocosta.Mural.Editor", category: "Formatação")

    private(set) var items: [(range: Range<Int>, replacement: [UInt16])] = []

    var isEmpty: Bool { items.isEmpty }

    mutating func replace(_ range: Range<Int>, with replacement: [UInt16]) {
        guard !(range.isEmpty && replacement.isEmpty) else { return }
        // Duas trocas no mesmo trecho não valem juntas: a segunda acharia o texto já mudado e podia passar do fim.
        if items.contains(where: { range.lowerBound < $0.range.upperBound && $0.range.lowerBound < range.upperBound }) {
            Self.logger.fault("Troca sobreposta descartada: \(range.lowerBound)..<\(range.upperBound)")
            return
        }
        items.append((range, replacement))
    }

    mutating func insert(_ replacement: [UInt16], at position: Int) {
        replace(position..<position, with: replacement)
    }

    mutating func delete(_ range: Range<Int>) {
        replace(range, with: [])
    }

    func apply(to units: [UInt16]) -> [UInt16] {
        var result = units
        for item in items.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            result.replaceSubrange(item.range, with: item.replacement)
        }
        return result
    }

    /// Onde a posição vai parar depois das trocas. Numa posição em que algo foi inserido, `after` a leva para depois do inserido (o
    /// cursor) e `false` a deixa antes; dentro de um trecho apagado, ela vai para onde ele estava (depois do que o substituiu, com
    /// `after`). O fim de um trecho trocado vale como depois dele: o começo do conteúdo continua o começo do conteúdo.
    func map(_ position: Int, after: Bool) -> Int {
        var shift = 0
        for item in items.sorted(by: { $0.range.lowerBound < $1.range.lowerBound }) {
            let range = item.range
            let delta = item.replacement.count - range.count
            if position < range.lowerBound { break }
            if position == range.lowerBound {
                return position + shift + (after ? item.replacement.count : 0)
            }
            if position >= range.upperBound {
                shift += delta
                continue
            }
            return range.lowerBound + shift + (after ? item.replacement.count : 0)
        }
        return position + shift
    }
}
