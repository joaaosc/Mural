import AppKit
import Observation
import SwiftUI

/// As paletas de cor do app, escolhidas nos Ajustes. Cada uma define os fundos (mural, página) e o papel dos cartões,
/// com variante clara, escura e de alto contraste: claro e escuro continuam seguindo o sistema.
///
/// As quatro primeiras foram desenhadas à mão; as outras saem de uma receita (`PaletteRecipe`), que só escolhe matiz,
/// saturação e profundidade. O `rawValue` vai para as preferências e para o estado de cada mural: nunca mude um nome.
enum ThemePalette: String, CaseIterable, Identifiable, Sendable {
    /// Os cinzas de sempre.
    case neutral
    /// Areia e linho; no escuro, grafite com um toque âmbar.
    case warm
    /// Azul-gelo; no escuro, grafite azulado.
    case cool
    /// Sálvia; no escuro, musgo.
    case sage
    case lavender
    case rose
    case peach
    case mint
    case sky
    case navy
    case olive
    case terracotta
    case graphite
    case plum

    var id: String { rawValue }

    var title: String {
        switch self {
        case .neutral: "Neutro"
        case .warm: "Quente"
        case .cool: "Frio"
        case .sage: "Verde"
        case .lavender: "Lavanda"
        case .rose: "Rosa"
        case .peach: "Pêssego"
        case .mint: "Menta"
        case .sky: "Céu"
        case .navy: "Marinho"
        case .olive: "Oliva"
        case .terracotta: "Terracota"
        case .graphite: "Grafite"
        case .plum: "Ameixa"
        }
    }

    /// A receita das paletas geradas; `nil` nas quatro desenhadas à mão. Matiz em graus, saturação HSL do mural no claro
    /// e profundidade (o quanto o mural escurece), as duas de 0 a 1.
    var recipe: PaletteRecipe? {
        switch self {
        case .neutral, .warm, .cool, .sage: nil
        case .lavender: PaletteRecipe(hue: 265, saturation: 0.35, depth: 0.2)
        case .rose: PaletteRecipe(hue: 345, saturation: 0.40, depth: 0.1)
        case .peach: PaletteRecipe(hue: 25, saturation: 0.55)
        case .mint: PaletteRecipe(hue: 155, saturation: 0.35)
        case .sky: PaletteRecipe(hue: 205, saturation: 0.50)
        case .navy: PaletteRecipe(hue: 222, saturation: 0.45, depth: 1)
        case .olive: PaletteRecipe(hue: 70, saturation: 0.30, depth: 0.6)
        case .terracotta: PaletteRecipe(hue: 14, saturation: 0.45, depth: 0.7)
        case .graphite: PaletteRecipe(hue: 215, saturation: 0.08, depth: 0.8)
        case .plum: PaletteRecipe(hue: 305, saturation: 0.28, depth: 0.7)
        }
    }

    /// O quanto a paleta é colorida, de 0 (cinza) a 1. Nas geradas, vem da saturação da receita (0,5 já conta como cheia);
    /// nas desenhadas à mão, o neutro é 0 e as outras três, 0,6, o que mantém nelas a cobertura de antes (0,42).
    var colorfulness: Double {
        if let recipe { return min(1, recipe.saturation / 0.5) }
        return self == .neutral ? 0 : 0.6
    }

    /// Quanto da cor do mural cobre o material da janela: sobe com a cor da paleta, de 0,3 no cinza até 0,5 na mais
    /// saturada, para o matiz aparecer através do vidro. Continua abaixo da barra lateral, que é bem mais encorpada.
    var boardTint: Double {
        0.3 + 0.2 * colorfulness
    }

    /// Onde, de 0 (topo) a 1 (pé), o gradiente do mural chega ao tom fundo. Nas geradas, quanto mais coloridas, mais cedo
    /// (até 0,75); as quatro desenhadas à mão ficam em 1, a parada de antes das paletas novas.
    var gradientDeepStop: Double {
        recipe == nil ? 1 : 1 - 0.25 * colorfulness
    }

    /// As cores de uma paleta, já dinâmicas (claro, escuro e alto contraste).
    struct Colors: Sendable {
        /// Fundo do mural e das coleções.
        let canvas: Color
        /// Tom mais fundo do mural, para o gradiente do fundo.
        let canvasDeep: Color
        /// Fundo das telas de detalhe e da barra lateral.
        let page: Color
        /// Papel dos cartões de texto.
        let paper: Color
        /// Folha de trás da pasta: entre o papel e o mural, opaca.
        let paperBack: Color
    }

    var colors: Colors { Self.colorsByPalette[self]! }

    /// Os tons da paleta numa aparência, em sRGB: a mesma conta que as cores dinâmicas fazem, sem passar pelo AppKit.
    func tones(_ appearance: PaletteAppearance) -> PaletteTones {
        Self.toneSets[self]!.tones(appearance)
    }

    /// Os tons são calculados uma vez por paleta (a receita faz uma busca por tom), e as cores dinâmicas, montadas a
    /// partir deles: `NSColor` dinâmico resolve claro, escuro e alto contraste na hora de desenhar.
    private static let toneSets: [ThemePalette: PaletteToneSet] = Dictionary(
        uniqueKeysWithValues: allCases.map { ($0, $0.recipe?.toneSet ?? $0.handmadeToneSet) })

    private static let colorsByPalette: [ThemePalette: Colors] = Dictionary(
        uniqueKeysWithValues: allCases.map { palette in
            let set = toneSets[palette]!
            let color = { (role: KeyPath<PaletteTones, PaletteRGB>) in Self.dynamic(set, role) }
            return (
                palette,
                Colors(
                    canvas: color(\.canvas), canvasDeep: color(\.canvasDeep), page: color(\.page),
                    paper: color(\.paper), paperBack: color(\.paperBack))
            )
        })

    /// As quatro desenhadas à mão. O mural claro e o papel escuro foram afinados para o papel ficar ao menos 1,3:1 sobre o
    /// mural (ver `PaletteRecipe`), como nas geradas.
    private var handmadeToneSet: PaletteToneSet {
        switch self {
        case .warm:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.888, 0.858, 0.808), canvasDeep: PaletteRGB(0.843, 0.808, 0.748),
                    page: PaletteRGB(0.962, 0.945, 0.915), paper: PaletteRGB(0.995, 0.985, 0.965),
                    paperBack: PaletteRGB(0.980, 0.968, 0.945)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.180, 0.165, 0.150), canvasDeep: PaletteRGB(0.140, 0.128, 0.115),
                    page: PaletteRGB(0.150, 0.138, 0.125), paper: PaletteRGB(0.260, 0.242, 0.222),
                    paperBack: PaletteRGB(0.240, 0.224, 0.206)))
        case .cool:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.838, 0.868, 0.908), canvasDeep: PaletteRGB(0.783, 0.823, 0.878),
                    page: PaletteRGB(0.935, 0.950, 0.970), paper: PaletteRGB(0.985, 0.990, 1.000),
                    paperBack: PaletteRGB(0.965, 0.975, 0.990)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.150, 0.165, 0.195), canvasDeep: PaletteRGB(0.110, 0.122, 0.150),
                    page: PaletteRGB(0.125, 0.138, 0.165), paper: PaletteRGB(0.227, 0.242, 0.277),
                    paperBack: PaletteRGB(0.212, 0.226, 0.258)))
        case .sage:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.844, 0.877, 0.844), canvasDeep: PaletteRGB(0.792, 0.832, 0.792),
                    page: PaletteRGB(0.940, 0.958, 0.940), paper: PaletteRGB(0.990, 0.995, 0.985),
                    paperBack: PaletteRGB(0.970, 0.980, 0.965)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.145, 0.170, 0.150), canvasDeep: PaletteRGB(0.105, 0.128, 0.110),
                    page: PaletteRGB(0.122, 0.142, 0.126), paper: PaletteRGB(0.219, 0.249, 0.226),
                    paperBack: PaletteRGB(0.202, 0.230, 0.208)))
        default:
            PaletteToneSet(
                light: PaletteTones(
                    canvas: PaletteRGB(0.867, 0.874, 0.886), canvasDeep: PaletteRGB(0.830, 0.838, 0.852),
                    page: PaletteRGB(0.957, 0.965, 0.976), paper: PaletteRGB(1, 1, 1),
                    paperBack: PaletteRGB(0.984, 0.985, 0.987)),
                dark: PaletteTones(
                    canvas: PaletteRGB(0.118, 0.122, 0.133), canvasDeep: PaletteRGB(0.092, 0.096, 0.106),
                    page: PaletteRGB(0.090, 0.094, 0.102), paper: PaletteRGB(0.203, 0.207, 0.219),
                    paperBack: PaletteRGB(0.191, 0.195, 0.207)))
        }
    }

    /// Uma cor que o AppKit resolve na aparência de quem desenha. As quatro variantes são calculadas uma vez, aqui; a
    /// resolução só escolhe uma delas.
    private static func dynamic(_ set: PaletteToneSet, _ role: KeyPath<PaletteTones, PaletteRGB>) -> Color {
        func nsColor(_ appearance: PaletteAppearance) -> NSColor {
            let rgb = set.tones(appearance)[keyPath: role]
            return NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
        }
        let light = nsColor(.light)
        let dark = nsColor(.dark)
        let lightHighContrast = nsColor(.lightHighContrast)
        let darkHighContrast = nsColor(.darkHighContrast)
        return Color(
            nsColor: NSColor(name: nil) { appearance in
                let match = appearance.bestMatch(from: [
                    .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
                ])
                return switch match {
                case .darkAqua: dark
                case .accessibilityHighContrastAqua: lightHighContrast
                case .accessibilityHighContrastDarkAqua: darkHighContrast
                default: light
                }
            })
    }
}

/// As paletas do app: a padrão, escolhida nos Ajustes e gravada nas preferências, e a ativa, a que as cores seguem. A
/// ativa é a padrão, a não ser que o mural da frente tenha tema próprio (guardado no estado de visualização dele, e não
/// aqui). Como `Theme` lê daqui, toda view que usa as cores do tema no `body` passa a depender da paleta ativa e é
/// redesenhada quando ela muda.
///
/// Nos testes, de interface ou de unidade, as preferências são as de um conjunto próprio: não mexem nas do app, e a paleta
/// escolhida neste Mac não muda o resultado deles.
@MainActor
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    /// A chave das preferências.
    static let key = "themePalette"

    /// A paleta padrão do app (Ajustes). Vale para todo mural sem tema próprio.
    var defaultPalette: ThemePalette {
        didSet {
            guard defaultPalette != oldValue else { return }
            preferences.set(defaultPalette.rawValue, forKey: Self.key)
            refreshActivePalette()
        }
    }

    /// A paleta em uso agora: a do mural da frente, se ele tiver uma, ou a padrão. Não é gravada nas preferências.
    private(set) var palette: ThemePalette

    /// Tema próprio do mural da frente, já validado; `nil` quando ele segue o padrão ou não há mural.
    private var boardPalette: ThemePalette?

    /// Aplica o tema do mural que passou à frente. Um nome que o app não conhece (arquivo de outra versão) vale como
    /// "sem tema próprio"; sem mural na frente, passe `nil`.
    func activate(boardTheme name: String?) {
        boardPalette = name.flatMap(ThemePalette.init(rawValue:))
        refreshActivePalette()
    }

    private func refreshActivePalette() {
        let next = boardPalette ?? defaultPalette
        if palette != next { palette = next }
    }

    /// As cores da paleta atual.
    var colors: ThemePalette.Colors { palette.colors }

    private let preferences: UserDefaults

    init(preferences: UserDefaults = ThemeStore.defaultPreferences()) {
        self.preferences = preferences
        let stored = preferences.string(forKey: Self.key).flatMap(ThemePalette.init(rawValue:)) ?? .neutral
        defaultPalette = stored
        palette = stored
    }

    static func defaultPreferences() -> UserDefaults {
        let isTesting = LaunchConfiguration.isUITesting || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard isTesting else { return .standard }
        return UserDefaults(suiteName: "com.joaocosta.Mural.uitests") ?? .standard
    }
}

#if DEBUG
#Preview("Paletas") {
    VStack(alignment: .leading, spacing: 12) {
        ForEach(ThemePalette.allCases) { palette in
            HStack(spacing: 8) {
                Text(palette.title).frame(width: 60, alignment: .leading)
                ForEach(
                    [
                        palette.colors.canvas, palette.colors.canvasDeep, palette.colors.page, palette.colors.paper,
                        palette.colors.paperBack,
                    ],
                    id: \.self
                ) { color in
                    RoundedRectangle(cornerRadius: 6).fill(color).frame(width: 44, height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                }
            }
        }
    }
    .padding(24)
}
#endif
