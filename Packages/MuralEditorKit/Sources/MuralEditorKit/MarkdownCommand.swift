import Foundation

/// Os estilos dentro da linha, cada um com o marcador do Markdown que envolve o trecho.
public nonisolated enum MarkdownInlineStyle: String, CaseIterable, Identifiable, Sendable {
    case bold
    case italic
    case strikethrough
    case code
    case highlight

    public var id: String { rawValue }

    /// O caractere do marcador e quantos dele envolvem o trecho: `**`, `*`, `~~`, `` ` `` e `==`.
    var marker: (character: UInt16, width: Int) {
        switch self {
        case .bold: (MarkdownUnits.star, 2)
        case .italic: (MarkdownUnits.star, 1)
        case .strikethrough: (MarkdownUnits.tilde, 2)
        case .code: (MarkdownUnits.backtick, 1)
        case .highlight: (MarkdownUnits.equals, 2)
        }
    }
}

/// O estilo de parágrafo de uma linha: corpo, títulos 1 a 3, citação ou bloco de código (cercado por três crases).
public nonisolated enum MarkdownParagraphStyle: String, CaseIterable, Identifiable, Sendable {
    case body
    case heading1
    case heading2
    case heading3
    case quote
    case code

    public var id: String { rawValue }
}

/// As listas: com marcadores (`- `), numerada (`1. `) e de tarefas (`- [ ] `).
public nonisolated enum MarkdownListStyle: String, CaseIterable, Identifiable, Sendable {
    case bullet
    case numbered
    case task

    public var id: String { rawValue }
}

/// Uma ação de formatação sobre o Markdown. Todas alternam: aplicar de novo onde já vale tira o estilo (o divisor, a tabela e o
/// link só inserem).
public nonisolated enum MarkdownCommand: Hashable, Sendable {
    case inline(MarkdownInlineStyle)
    case paragraph(MarkdownParagraphStyle)
    case list(MarkdownListStyle)
    /// A linha divisória (`---`), num bloco próprio.
    case divider
    /// Uma tabela de duas colunas com cabeçalho e duas linhas, num bloco próprio.
    case table
    /// A seleção vira o texto do link; sem seleção, entra um link com o nome do site.
    case link(URL)
}

/// O texto depois de uma ação e a seleção nele, em unidades UTF-16 (as do `NSRange`).
public nonisolated struct MarkdownEdit: Equatable, Sendable {
    public var text: String
    public var selection: Range<Int>

    public init(text: String, selection: Range<Int>) {
        self.text = text
        self.selection = selection
    }
}

/// O que vale onde está a seleção, para a barra mostrar os botões ligados: os estilos de linha que envolvem a seleção inteira, o
/// estilo de parágrafo e a lista da primeira linha.
public nonisolated struct MarkdownFormattingState: Equatable, Sendable {
    public var inline: Set<MarkdownInlineStyle> = []
    public var paragraph: MarkdownParagraphStyle = .body
    public var list: MarkdownListStyle?

    public init(inline: Set<MarkdownInlineStyle> = [], paragraph: MarkdownParagraphStyle = .body, list: MarkdownListStyle? = nil) {
        self.inline = inline
        self.paragraph = paragraph
        self.list = list
    }
}
