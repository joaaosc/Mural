import Foundation

/// Palavras e caracteres do texto, como a pessoa os vê: sem as linhas de imagens e de cartões embutidos, sem as cercas dos blocos de
/// código, sem as linhas divisórias e de alinhamento das tabelas, e sem os marcadores de título, citação e lista. Palavra é um trecho
/// entre espaços com ao menos uma letra ou um número (um "-" solto não conta); caracteres não contam as quebras de linha.
public nonisolated struct TextCounts: Equatable, Sendable {
    public var words: Int
    public var characters: Int

    public static let zero = TextCounts(words: 0, characters: 0)

    public init(words: Int, characters: Int) {
        self.words = words
        self.characters = characters
    }

    public init(markdown: String) {
        let source = MarkdownSource(markdown)
        var words = 0
        var characters = 0
        for (index, line) in source.lines.enumerated() where !source.isProtected(index) {
            let fence = source.fence(ofLine: index)
            if let fence, index == fence.open || index == fence.close { continue }
            let content = source.string((fence == nil ? line.markerEnd : line.start)..<line.end)
            guard !Self.isRule(content) else { continue }
            characters += content.count
            words += content.split(whereSeparator: \.isWhitespace).count { $0.contains { $0.isLetter || $0.isNumber } }
        }
        self.init(words: words, characters: characters)
    }

    /// Uma linha divisória (`---`, `***`) ou a linha de alinhamento de uma tabela (`| --- | :-: |`).
    private static func isRule(_ line: String) -> Bool {
        let marks = line.filter { !$0.isWhitespace }
        guard marks.count >= 3 else { return false }
        if Set(marks).count == 1, ["-", "*", "_"].contains(marks.first) { return true }
        return marks.contains("|") && marks.contains("-") && marks.allSatisfy { "|-:".contains($0) }
    }
}
