import SwiftUI

/// Uma cor em sRGB, com os componentes entre 0 e 1. É a forma "crua" das cores das paletas: dá para fazer conta com ela
/// (misturar, medir contraste) sem passar pelo AppKit, e só no fim ela vira `NSColor` ou `Color`.
nonisolated struct PaletteRGB: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(_ red: Double, _ green: Double, _ blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    static let black = PaletteRGB(0, 0, 0)
    static let white = PaletteRGB(1, 1, 1)

    /// Aproxima a cor de `other` na proporção `fraction` (0 = esta cor, 1 = a outra), canal a canal.
    func mixed(with other: PaletteRGB, fraction: Double) -> PaletteRGB {
        PaletteRGB(
            red + (other.red - red) * fraction,
            green + (other.green - green) * fraction,
            blue + (other.blue - blue) * fraction)
    }

    /// Uma cor fixa do SwiftUI: já resolvida, não depende da aparência de quem desenha nem precisa ser reavaliada.
    func color(opacity: Double = 1) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
    }

    /// Multiplica os três canais: com `factor` abaixo de 1, escurece mantendo o matiz.
    func scaled(by factor: Double) -> PaletteRGB {
        PaletteRGB(red * factor, green * factor, blue * factor)
    }

    /// A luminância relativa da WCAG 2: o quanto de luz a cor emite para o olho, de 0 (preto) a 1 (branco). Cada canal
    /// sai da curva do sRGB para a escala linear antes de somar, e o verde pesa mais porque o olho é mais sensível a ele.
    var relativeLuminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// A razão de contraste da WCAG 2 entre duas cores: de 1:1 (iguais) a 21:1 (preto no branco). A ordem não importa.
    static func contrastRatio(_ first: PaletteRGB, _ second: PaletteRGB) -> Double {
        let (a, b) = (first.relativeLuminance, second.relativeLuminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// Uma cor pelo matiz (graus), saturação e luminosidade do modelo HSL, os três de 0 a 1 menos o matiz.
    static func hsl(hue: Double, saturation: Double, lightness: Double) -> PaletteRGB {
        let chroma = (1 - abs(2 * lightness - 1)) * saturation
        let sector = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let secondary = chroma * (1 - abs(sector.truncatingRemainder(dividingBy: 2) - 1))
        let (r, g, b): (Double, Double, Double) =
            switch sector {
            case ..<1: (chroma, secondary, 0)
            case ..<2: (secondary, chroma, 0)
            case ..<3: (0, chroma, secondary)
            case ..<4: (0, secondary, chroma)
            case ..<5: (secondary, 0, chroma)
            default: (chroma, 0, secondary)
            }
        let lift = lightness - chroma / 2
        return PaletteRGB(r + lift, g + lift, b + lift)
    }

    /// A cor de um matiz e saturação HSL cuja luminância relativa é `luminance`. Com matiz e saturação fixos, a
    /// luminância só cresce com a luminosidade HSL, então uma busca binária acha o tom: é o que faz um amarelo e um azul
    /// da mesma receita terem o mesmo contraste com o papel, embora o amarelo pareça mais claro na mesma luminosidade HSL.
    static func tone(hue: Double, saturation: Double, luminance: Double) -> PaletteRGB {
        var low = 0.0
        var high = 1.0
        for _ in 0..<32 {
            let middle = (low + high) / 2
            if hsl(hue: hue, saturation: saturation, lightness: middle).relativeLuminance < luminance {
                low = middle
            } else {
                high = middle
            }
        }
        return hsl(hue: hue, saturation: saturation, lightness: (low + high) / 2)
    }
}

/// As cinco cores de uma paleta numa aparência (claro, escuro ou um dos dois com Aumentar Contraste).
nonisolated struct PaletteTones: Equatable, Sendable {
    var canvas: PaletteRGB
    var canvasDeep: PaletteRGB
    var page: PaletteRGB
    var paper: PaletteRGB
    var paperBack: PaletteRGB

    /// Quanto o alto contraste afasta fundo e papel um do outro.
    static let contrastStep = 0.08

    /// A sombra dos cartões é o tom fundo do mural, escurecido, em vez de preto: fica com o matiz do fundo, como a sombra
    /// de um papel sobre uma mesa colorida.
    static let shadowDarkening = 0.35
    /// Mais opaca que o preto a 10 % de antes porque a cor dela é mais clara: escurece o mural na mesma medida (cerca de
    /// 10 % do tom), e os testes conferem isso em todas as paletas.
    static let shadowOpacity = 0.15

    /// A cor da sombra dos cartões (a opacidade vem à parte, em `shadowOpacity`).
    var shadow: PaletteRGB { canvasDeep.scaled(by: Self.shadowDarkening) }

    /// Com Aumentar Contraste, os fundos escurecem nos dois modos, para o papel se destacar mais; o papel clareia no
    /// escuro (no claro ele já está no limite).
    func increasingContrast(isDark: Bool) -> PaletteTones {
        let darken = { (color: PaletteRGB) in color.mixed(with: .black, fraction: Self.contrastStep) }
        return PaletteTones(
            canvas: darken(canvas),
            canvasDeep: darken(canvasDeep),
            page: darken(page),
            paper: isDark ? paper.mixed(with: .white, fraction: Self.contrastStep) : paper,
            paperBack: isDark ? paperBack.mixed(with: .white, fraction: Self.contrastStep) : paperBack)
    }
}

/// As quatro aparências em que uma paleta é desenhada.
nonisolated enum PaletteAppearance: CaseIterable, Sendable {
    case light
    case dark
    case lightHighContrast
    case darkHighContrast

    init(colorScheme: ColorScheme, contrast: ColorSchemeContrast) {
        switch (colorScheme, contrast) {
        case (.dark, .increased): self = .darkHighContrast
        case (.dark, _): self = .dark
        case (_, .increased): self = .lightHighContrast
        default: self = .light
        }
    }

    var isDark: Bool { self == .dark || self == .darkHighContrast }
}

/// Os tons de uma paleta no claro e no escuro; os de alto contraste saem destes dois pela mesma regra para todas.
nonisolated struct PaletteToneSet: Sendable {
    var light: PaletteTones
    var dark: PaletteTones

    func tones(_ appearance: PaletteAppearance) -> PaletteTones {
        switch appearance {
        case .light: light
        case .dark: dark
        case .lightHighContrast: light.increasingContrast(isDark: false)
        case .darkHighContrast: dark.increasingContrast(isDark: true)
        }
    }
}

/// A receita de uma paleta gerada: só o matiz, a saturação e a profundidade mudam de uma paleta para outra; cada uma das
/// cinco cores sai numa luminância relativa fixa (`Step`), e é isso que garante o contraste igual em todas.
///
/// Os passos foram escolhidos para o papel ter ao menos 1,3:1 sobre o mural (o cartão se destaca do fundo sem borda) e o
/// texto principal, ao menos 4,5:1 sobre o papel; os testes conferem as duas razões nas quatro aparências.
nonisolated struct PaletteRecipe: Equatable, Sendable {
    /// O matiz, em graus (0 vermelho, 120 verde, 240 azul).
    var hue: Double
    /// A saturação HSL do mural no claro, de 0 (cinza) a 1. Página, papel e o modo escuro usam frações dela.
    var saturation: Double
    /// De 0 a 1: escurece o mural (e um pouco a página), para paletas mais densas, como Marinho e Grafite.
    var depth: Double = 0

    /// As luminâncias relativas de cada cor. No claro, o papel é quase branco e o mural fica em 0,70 (0,64 com
    /// profundidade máxima); no escuro, o mural fica perto de 0,02 e o papel em 0,052, o que dá de 1,42 a 1,50:1 entre o
    /// papel e o mural (a folha de trás da pasta é que fica perto de 1,33:1 do mural).
    enum Step {
        static let lightCanvas = 0.70
        static let lightDepth = 0.06
        static let lightDeepGap = 0.05
        static let lightPage = 0.85
        static let lightPaper = 0.955
        static let lightPaperBack = 0.925

        static let darkCanvas = 0.022
        static let darkDepth = 0.004
        static let darkDeepFactor = 0.72
        static let darkPageFactor = 0.8
        static let darkPaper = 0.052
        static let darkPaperBack = 0.046
    }

    var toneSet: PaletteToneSet {
        PaletteToneSet(light: lightTones, dark: darkTones)
    }

    private var lightTones: PaletteTones {
        let canvas = Step.lightCanvas - Step.lightDepth * depth
        // Quanto mais saturada a paleta, mais fundo o tom de baixo do gradiente: o mural ganha profundidade com a cor.
        let deep = canvas - Step.lightDeepGap * (1 + saturation)
        return PaletteTones(
            canvas: tone(saturation, canvas),
            canvasDeep: tone(min(1, saturation * 1.1), deep),
            page: tone(saturation * 0.8, Step.lightPage - Step.lightDepth * depth / 2),
            paper: tone(saturation * 0.9, Step.lightPaper),
            paperBack: tone(saturation * 0.9, Step.lightPaperBack))
    }

    /// No escuro a saturação cai: a mesma saturação HSL num tom escuro fica forte demais e "suja" o fundo.
    private var darkTones: PaletteTones {
        let saturation = saturation * 0.6
        let canvas = Step.darkCanvas - Step.darkDepth * depth
        return PaletteTones(
            canvas: tone(saturation, canvas),
            canvasDeep: tone(saturation, canvas * Step.darkDeepFactor),
            page: tone(saturation * 0.9, canvas * Step.darkPageFactor),
            paper: tone(saturation * 0.65, Step.darkPaper),
            paperBack: tone(saturation * 0.65, Step.darkPaperBack))
    }

    private func tone(_ saturation: Double, _ luminance: Double) -> PaletteRGB {
        PaletteRGB.tone(hue: hue, saturation: saturation, luminance: luminance)
    }
}
