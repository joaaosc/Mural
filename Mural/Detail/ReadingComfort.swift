import SwiftUI

/// Fonte do texto corrido: com serifa (New York) ou sem serifa (San Francisco), as duas do próprio sistema.
enum ReadingFontDesign: String, CaseIterable, Identifiable, Sendable {
    case serif
    case sans

    var id: String { rawValue }

    var title: String {
        switch self {
        case .serif: String(localized: "Com serifa", comment: "Fonte da leitura")
        case .sans: String(localized: "Sem serifa", comment: "Fonte da leitura")
        }
    }

    /// O desenho que a nota passa às fontes do estilo do Markdown.
    var swiftUIDesign: Font.Design {
        switch self {
        case .serif: .serif
        case .sans: .default
        }
    }

    /// A família no CSS do livro. `ui-serif` e `system-ui` são as fontes do sistema (New York e San Francisco) dentro do WebKit.
    var cssFamily: String {
        switch self {
        case .serif: "ui-serif, 'New York', serif"
        case .sans: "system-ui, -apple-system, sans-serif"
        }
    }
}

/// Espaço entre as linhas do texto corrido, em três passos.
enum ReadingLineSpacing: String, CaseIterable, Identifiable, Sendable {
    case compact
    case normal
    case loose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: String(localized: "Compacta", comment: "Entrelinha da leitura")
        case .normal: String(localized: "Normal", comment: "Entrelinha da leitura")
        case .loose: String(localized: "Ampla", comment: "Entrelinha da leitura")
        }
    }

    /// Pontos entre as linhas da nota na escala 1 do texto; o passo normal é o de antes do menu (5 pt).
    var noteSpacing: Double {
        switch self {
        case .compact: 3
        case .normal: 5
        case .loose: 8
        }
    }

    /// O `line-height` do livro; o passo normal é o 1,5 que a folha de estilo já usava.
    var cssLineHeight: Double {
        switch self {
        case .compact: 1.3
        case .normal: 1.5
        case .loose: 1.75
        }
    }
}

/// A fonte do LIVRO: a da editora (padrão) ou uma das duas do sistema. Preferência separada da nota (`ReadingFontDesign`): o
/// livro abre como a editora o compôs, e só vira New York ou San Francisco se a pessoa pedir.
enum BookFont: String, CaseIterable, Identifiable, Sendable {
    case original
    case serif
    case sans

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: String(localized: "Original", comment: "Fonte da editora do livro, sem troca")
        case .serif: ReadingFontDesign.serif.title
        case .sans: ReadingFontDesign.sans.title
        }
    }

    /// O desenho que o CSS do app impõe; `nil` na fonte da editora (o app não escreve `font-family`).
    var design: ReadingFontDesign? {
        switch self {
        case .original: nil
        case .serif: .serif
        case .sans: .sans
        }
    }
}

/// A entrelinha do LIVRO: a da editora (padrão) ou um dos três passos. Só é imposta quando a pessoa escolhe um passo.
enum BookLineSpacing: String, CaseIterable, Identifiable, Sendable {
    case original
    case compact
    case normal
    case loose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: String(localized: "Original", comment: "Entrelinha da editora do livro, sem troca")
        case .compact: ReadingLineSpacing.compact.title
        case .normal: ReadingLineSpacing.normal.title
        case .loose: ReadingLineSpacing.loose.title
        }
    }

    /// O passo que o CSS do app impõe; `nil` na entrelinha da editora (o app não escreve `line-height`).
    var spacing: ReadingLineSpacing? {
        switch self {
        case .original: nil
        case .compact: .compact
        case .normal: .normal
        case .loose: .loose
        }
    }
}

/// O papel do livro: o do tema do mural, sépia ou escuro. A nota não usa: o papel dela é o fundo da página, que não é do estilo
/// do pacote de texto (ele só leva fontes e espaçamentos).
enum ReadingPaper: String, CaseIterable, Identifiable, Sendable {
    case theme
    case sepia
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .theme: String(localized: "Tema", comment: "Papel da leitura: o do tema do mural")
        case .sepia: String(localized: "Sépia", comment: "Papel da leitura")
        case .dark: String(localized: "Escuro", comment: "Papel da leitura")
        }
    }

    /// A cor do papel e a da tinta. O papel do tema vem da paleta do mural na aparência de agora (`themePaper`).
    func look(themePaper: PaletteRGB, appearance: PaletteAppearance) -> ReadingPaperLook {
        switch self {
        case .theme:
            ReadingPaperLook(
                paper: themePaper, ink: appearance.isDark ? .white : .black, inkOpacity: ReadingPaperLook.defaultInkOpacity,
                isDark: appearance.isDark)
        case .sepia:
            ReadingPaperLook(paper: PaletteRGB(0.957, 0.925, 0.847), ink: PaletteRGB(0.231, 0.184, 0.125), inkOpacity: 1, isDark: false)
        case .dark:
            ReadingPaperLook(
                paper: PaletteRGB(0.110, 0.110, 0.118), ink: .white, inkOpacity: ReadingPaperLook.defaultInkOpacity, isDark: true)
        }
    }
}

/// O papel e a tinta de uma página de livro, já resolvidos.
struct ReadingPaperLook: Equatable, Sendable {
    var paper: PaletteRGB
    var ink: PaletteRGB
    /// A tinta é um pouco translúcida (como o texto principal do sistema): o contraste vale para ela já sobre o papel.
    var inkOpacity: Double
    /// O livro usa o esquema escuro do WebKit (barras de rolagem e controles de formulário).
    var isDark: Bool

    static let defaultInkOpacity = 0.86

    /// A tinta misturada ao papel, a cor que o olho vê: base do teste de contraste (WCAG 2, mínimo 4,5:1).
    var effectiveInk: PaletteRGB { ink.mixed(with: paper, fraction: 1 - inkOpacity) }

    var contrastRatio: Double { PaletteRGB.contrastRatio(effectiveInk, paper) }
}

/// As três escolhas do menu "Aa", do jeito que o resto do app as lê.
struct ReadingComfort: Equatable, Sendable {
    /// Chaves das preferências do app. Não mudam de nome: o valor gravado é o `rawValue` de cada tipo.
    static let fontDesignKey = "readingFontDesign"
    static let lineSpacingKey = "readingLineSpacing"
    static let paperKey = "readingPaper"
    /// Fonte e entrelinha do LIVRO, em chaves próprias: o padrão deles é "Original", e o da nota segue o de sempre.
    static let bookFontKey = "bookReadingFont"
    static let bookLineSpacingKey = "bookReadingLineSpacing"

    var fontDesign = ReadingFontDesign.serif
    var lineSpacing = ReadingLineSpacing.normal
    var paper = ReadingPaper.theme

    /// Muda quando o texto da nota é refeito por causa do conforto (fonte ou entrelinha): a página guarda o trecho que se lia.
    var noteLayoutKey: Int {
        (ReadingFontDesign.allCases.firstIndex(of: fontDesign) ?? 0) * 10 + (ReadingLineSpacing.allCases.firstIndex(of: lineSpacing) ?? 0)
    }
}

extension EnvironmentValues {
    /// O conforto da nota aberta. Fora da página de leitura (boas-vindas, prévias) vale o padrão: a nota de sempre.
    @Entry var readingComfort = ReadingComfort()
}

/// Lê e grava as preferências do conforto. Uma view que só lê usa `value`; o menu usa os `Binding`s (`$fontDesign`…).
struct ReadingComfortPreference: DynamicProperty {
    @AppStorage(ReadingComfort.fontDesignKey) var fontDesign = ReadingFontDesign.serif
    @AppStorage(ReadingComfort.lineSpacingKey) var lineSpacing = ReadingLineSpacing.normal
    @AppStorage(ReadingComfort.paperKey) var paper = ReadingPaper.theme
    @AppStorage(ReadingComfort.bookFontKey) var bookFont = BookFont.original
    @AppStorage(ReadingComfort.bookLineSpacingKey) var bookLineSpacing = BookLineSpacing.original

    var value: ReadingComfort {
        ReadingComfort(fontDesign: fontDesign, lineSpacing: lineSpacing, paper: paper)
    }
}
