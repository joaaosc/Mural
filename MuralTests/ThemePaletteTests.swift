import AppKit
import Foundation
import SwiftUI
import Testing

@testable import Mural

@Suite("Paleta de cores")
@MainActor
struct ThemePaletteTests {
    private func makeDefaults() -> UserDefaults {
        let name = "ThemePaletteTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("Nos testes, a paleta escolhida neste Mac não vale: as preferências são de um conjunto próprio")
    func testsIgnoreThePaletteOfTheApp() {
        #expect(ThemeStore.defaultPreferences() !== UserDefaults.standard)
        #expect(ThemeStore.shared.palette == .neutral)
    }

    @Test("Sem nada guardado, começa no neutro")
    func defaultsToNeutral() {
        #expect(ThemeStore(preferences: makeDefaults()).palette == .neutral)
    }

    @Test("Grava a mudança e lê de volta")
    func savesAndReads() {
        let defaults = makeDefaults()
        let store = ThemeStore(preferences: defaults)
        store.defaultPalette = .warm
        #expect(defaults.string(forKey: ThemeStore.key) == "warm")
        #expect(ThemeStore(preferences: defaults).defaultPalette == .warm)
    }

    @Test("Mural com tema próprio usa o dele; sem tema, a paleta padrão")
    func boardThemeOverridesTheDefault() {
        let store = ThemeStore(preferences: makeDefaults())
        store.defaultPalette = .cool
        #expect(store.palette == .cool)

        store.activate(boardTheme: "warm")
        #expect(store.palette == .warm)

        // Outra aba, sem tema próprio: volta ao padrão.
        store.activate(boardTheme: nil)
        #expect(store.palette == .cool)

        // Sem aba nenhuma, também.
        store.activate(boardTheme: "sage")
        store.activate(boardTheme: nil)
        #expect(store.palette == .cool)
    }

    @Test("Mudar o padrão nos Ajustes muda a ativa só se o mural da frente não tem tema próprio")
    func changingTheDefaultFollowsTheFrontBoard() {
        let defaults = makeDefaults()
        let store = ThemeStore(preferences: defaults)
        store.defaultPalette = .sage
        #expect(store.palette == .sage)

        store.activate(boardTheme: "warm")
        store.defaultPalette = .cool
        #expect(store.palette == .warm)
        // A paleta ativa não vai para as preferências, só a padrão.
        #expect(defaults.string(forKey: ThemeStore.key) == "cool")

        store.activate(boardTheme: nil)
        #expect(store.palette == .cool)
    }

    @Test("Nome de tema que o app não conhece vale como sem tema próprio")
    func unknownBoardThemeFallsBack() {
        let store = ThemeStore(preferences: makeDefaults())
        store.activate(boardTheme: "roxo")
        #expect(store.palette == store.defaultPalette)
    }

    @Test("Valor desconhecido vale como neutro")
    func invalidValueFallsBack() {
        let defaults = makeDefaults()
        defaults.set("roxo", forKey: ThemeStore.key)
        #expect(ThemeStore(preferences: defaults).defaultPalette == .neutral)
    }

    /// As aparências de alto contraste só existem como aparência efetiva com a opção do sistema ligada
    /// (`NSAppearance(named:)` devolve a comum), então ficam fora daqui: conferir à mão com Aumentar Contraste.
    @Test("Toda paleta resolve as cores no claro e no escuro, com o papel mais claro que o mural")
    func everyPaletteResolves() {
        for palette in ThemePalette.allCases {
            let colors = palette.colors
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let canvas = Self.resolved(colors.canvas, in: appearance)
                let paper = Self.resolved(colors.paper, in: appearance)
                // Nos dois modos o papel é mais claro que o mural: é o que faz o cartão se destacar.
                #expect(
                    paper.brightnessComponent > canvas.brightnessComponent,
                    "\(palette) em \(appearance.rawValue): o papel é mais claro que o mural")
            }
        }
    }

    @Test("O escuro das paletas com matiz é mais claro que o quase-preto do neutro")
    func tintedDarkIsLighterThanNeutral() {
        let neutral = Self.resolved(ThemePalette.neutral.colors.canvas, in: .darkAqua).brightnessComponent
        for palette in ThemePalette.allCases where palette != .neutral {
            #expect(Self.resolved(palette.colors.canvas, in: .darkAqua).brightnessComponent > neutral)
        }
    }

    // MARK: - Paletas geradas e contraste

    /// Texto principal sobre o papel: o mínimo da WCAG para texto comum (nível AA).
    static let minimumTextContrast = 4.5
    /// Papel sobre o mural: o cartão precisa se destacar do fundo sem borda. Não há número da WCAG para isso (os 3:1 de
    /// componentes valem para bordas e ícones, não para o fundo de um cartão com sombra); 1,3:1 é o que as paletas
    /// desenhadas à mão já davam, depois de afinadas, e o que separa o cartão do mural com Reduzir Transparência.
    static let minimumPaperContrast = 1.3

    @Test("Os nomes guardados das paletas não mudam: vão para as preferências e para o estado de cada mural")
    func rawValuesAreStable() {
        #expect(
            ThemePalette.allCases.map(\.rawValue) == [
                "neutral", "warm", "cool", "sage", "lavender", "rose", "peach", "mint", "sky", "navy", "olive",
                "terracotta", "graphite", "plum",
            ])
        #expect(Set(ThemePalette.allCases.map(\.title)).count == ThemePalette.allCases.count, "nomes repetidos")
        #expect(ThemePalette.lavender.title == "Lavanda")
        #expect(ThemePalette.plum.title == "Ameixa")
    }

    @Test("As quatro de sempre continuam desenhadas à mão; as dez novas saem da receita")
    func recipesCoverOnlyTheNewPalettes() {
        let handmade: [ThemePalette] = [.neutral, .warm, .cool, .sage]
        for palette in ThemePalette.allCases {
            #expect((palette.recipe == nil) == handmade.contains(palette), "\(palette)")
        }
    }

    @Test("A fórmula de contraste da WCAG dá os valores conhecidos")
    func contrastFormulaMatchesWCAG() {
        #expect(abs(PaletteRGB.contrastRatio(.black, .white) - 21) < 0.001)
        #expect(abs(PaletteRGB.contrastRatio(.white, .white) - 1) < 0.001)
        // #777777 sobre branco: 4,48:1, o cinza clássico que fica logo abaixo do AA.
        let gray = PaletteRGB(0x77 / 255.0, 0x77 / 255.0, 0x77 / 255.0)
        #expect(abs(PaletteRGB.contrastRatio(gray, .white) - 4.48) < 0.01)
        #expect(PaletteRGB.contrastRatio(.white, gray) == PaletteRGB.contrastRatio(gray, .white))
    }

    @Test("O tom da receita acerta a luminância pedida, em qualquer matiz", arguments: [0.0, 70, 155, 222, 305])
    func toneHitsTheRequestedLuminance(hue: Double) {
        for luminance in [0.022, 0.052, 0.70, 0.955] {
            let tone = PaletteRGB.tone(hue: hue, saturation: 0.4, luminance: luminance)
            #expect(abs(tone.relativeLuminance - luminance) < 0.001, "matiz \(hue), luminância \(luminance)")
            for channel in [tone.red, tone.green, tone.blue] {
                #expect((0...1).contains(channel))
            }
        }
    }

    @Test("Toda paleta tem contraste suficiente, nos dois modos e com Aumentar Contraste", arguments: ThemePalette.allCases)
    func everyPaletteHasEnoughContrast(palette: ThemePalette) {
        for appearance in PaletteAppearance.allCases {
            let tones = palette.tones(appearance)
            let text = Self.primaryText(over: tones.paper, dark: appearance.isDark)
            let textContrast = PaletteRGB.contrastRatio(text, tones.paper)
            let paperContrast = PaletteRGB.contrastRatio(tones.paper, tones.canvas)
            #expect(textContrast >= Self.minimumTextContrast, "\(palette) \(appearance): texto \(textContrast)")
            #expect(paperContrast >= Self.minimumPaperContrast, "\(palette) \(appearance): papel \(paperContrast)")
            // O mural mais fundo também: o cartão pode estar na parte de baixo do gradiente.
            #expect(PaletteRGB.contrastRatio(tones.paper, tones.canvasDeep) >= paperContrast)
        }
    }

    @Test("As cores dinâmicas resolvem nos mesmos tons que a conta pura", arguments: ThemePalette.allCases)
    func dynamicColorsMatchTheTones(palette: ThemePalette) {
        for (name, appearance) in [(NSAppearance.Name.aqua, PaletteAppearance.light), (.darkAqua, .dark)] {
            let tones = palette.tones(appearance)
            let pairs: [(Color, PaletteRGB)] = [
                (palette.colors.canvas, tones.canvas), (palette.colors.canvasDeep, tones.canvasDeep),
                (palette.colors.page, tones.page), (palette.colors.paper, tones.paper),
                (palette.colors.paperBack, tones.paperBack),
            ]
            for (color, expected) in pairs {
                let resolved = Self.resolved(color, in: name)
                #expect(abs(resolved.redComponent - expected.red) < 0.002, "\(palette) \(name.rawValue)")
                #expect(abs(resolved.greenComponent - expected.green) < 0.002, "\(palette) \(name.rawValue)")
                #expect(abs(resolved.blueComponent - expected.blue) < 0.002, "\(palette) \(name.rawValue)")
            }
        }
    }

    @Test("O gradiente só adianta a parada nas paletas geradas; as quatro desenhadas à mão ficam em 1")
    func gradientStopOnlyMovesForGeneratedPalettes() {
        for palette in [ThemePalette.neutral, .warm, .cool, .sage] {
            #expect(palette.gradientDeepStop == 1, "\(palette)")
        }
        for palette in ThemePalette.allCases where palette.recipe != nil {
            #expect((0.75...1).contains(palette.gradientDeepStop), "\(palette)")
        }
        #expect(ThemePalette.peach.gradientDeepStop == 0.75, "saturação 0,55 já conta como cheia")
    }

    @Test("A cobertura do mural sobe com a cor da paleta, de 0,3 até 0,5, e as três de matiz manual ficam como antes")
    func boardTintFollowsColorfulness() {
        #expect(ThemePalette.neutral.boardTint == 0.3)
        for palette in [ThemePalette.warm, .cool, .sage] {
            #expect(abs(palette.boardTint - 0.42) < 0.0001, "\(palette)")
        }
        for palette in ThemePalette.allCases {
            #expect((0.3...0.5).contains(palette.boardTint), "\(palette)")
        }
        #expect(ThemePalette.peach.boardTint > ThemePalette.lavender.boardTint, "mais saturada, mais cor")
        #expect(ThemePalette.graphite.boardTint < ThemePalette.lavender.boardTint, "quase cinza, quase o neutro")
    }

    @Test("A sombra colorida escurece o mural quase como o preto a 10 % de antes", arguments: ThemePalette.allCases)
    func coloredShadowKeepsTheIntensity(palette: ThemePalette) {
        for appearance in PaletteAppearance.allCases {
            let tones = palette.tones(appearance)
            let canvas = tones.canvas.relativeLuminance
            let withBlack = tones.canvas.mixed(with: .black, fraction: 0.10).relativeLuminance
            let withShadow = tones.canvas.mixed(with: tones.shadow, fraction: PaletteTones.shadowOpacity).relativeLuminance
            let ratio = (canvas - withShadow) / (canvas - withBlack)
            #expect((0.8...1.2).contains(ratio), "\(palette) \(appearance): \(ratio)")
        }
    }

    // MARK: Aparências, extremos da receita e sombra

    @Test("A aparência sai do esquema de cores e do contraste, nas quatro combinações")
    func appearanceFollowsSchemeAndContrast() {
        #expect(PaletteAppearance(colorScheme: .light, contrast: .standard) == .light)
        #expect(PaletteAppearance(colorScheme: .dark, contrast: .standard) == .dark)
        #expect(PaletteAppearance(colorScheme: .light, contrast: .increased) == .lightHighContrast)
        #expect(PaletteAppearance(colorScheme: .dark, contrast: .increased) == .darkHighContrast)
    }

    @Test("tone nos extremos: saturação 0 dá cinza, 1 dá cor viva, luminância 0 e 1 dão preto e branco")
    func toneAtTheExtremes() {
        let gray = PaletteRGB.tone(hue: 200, saturation: 0, luminance: 0.5)
        #expect(abs(gray.red - gray.green) < 0.0001 && abs(gray.green - gray.blue) < 0.0001, "\(gray)")
        #expect(abs(gray.relativeLuminance - 0.5) < 0.001)

        let vivid = PaletteRGB.tone(hue: 120, saturation: 1, luminance: 0.3)
        #expect(vivid.green > vivid.red && vivid.green > vivid.blue, "\(vivid)")
        #expect(abs(vivid.relativeLuminance - 0.3) < 0.001)

        #expect(PaletteRGB.tone(hue: 30, saturation: 0.5, luminance: 0).relativeLuminance < 0.001)
        #expect(PaletteRGB.tone(hue: 30, saturation: 0.5, luminance: 1).relativeLuminance > 0.999)
    }

    @Test("O matiz 360 é o mesmo que 0, e matiz negativo ou acima de 360 dá a volta")
    func hueWrapsAround() {
        #expect(PaletteRGB.tone(hue: 360, saturation: 0.6, luminance: 0.4) == PaletteRGB.tone(hue: 0, saturation: 0.6, luminance: 0.4))
        #expect(PaletteRGB.tone(hue: -60, saturation: 0.6, luminance: 0.4) == PaletteRGB.tone(hue: 300, saturation: 0.6, luminance: 0.4))
        #expect(PaletteRGB.tone(hue: 420, saturation: 0.6, luminance: 0.4) == PaletteRGB.tone(hue: 60, saturation: 0.6, luminance: 0.4))
    }

    @Test("Theme.canvas(for:in:) devolve o fundo da paleta dada, e não o do neutro, em cada aparência")
    func canvasFollowsTheGivenPalette() {
        for appearance in PaletteAppearance.allCases {
            let expected = ThemePalette.lavender.tones(appearance).canvas
            let got = Self.resolved(Theme.canvas(for: appearance, in: .lavender), in: .aqua)
            #expect(abs(got.redComponent - expected.red) < 0.002, "\(appearance)")
            #expect(abs(got.blueComponent - expected.blue) < 0.002, "\(appearance)")
            #expect(Theme.canvas(for: appearance, in: .lavender) != Theme.canvas(for: appearance, in: .neutral))
        }
    }

    @Test("A sombra do cartão, desenhada de verdade, escurece o fundo logo abaixo dele e não longe dele")
    func cardShadowDarkensTheBackground() throws {
        let content = Color.white.frame(width: 100, height: 100)
            .overlay { Rectangle().fill(.white).frame(width: 40, height: 40).cardShadow() }
        // O cartão vai de 30 a 70; a sombra desce 3 pontos e se espalha por 6.
        let below = try RenderedPixel.read(content, size: CGSize(width: 100, height: 100), at: CGPoint(x: 50, y: 74))
        let far = try RenderedPixel.read(content, size: CGSize(width: 100, height: 100), at: CGPoint(x: 5, y: 5))
        #expect(far.red > 0.99, "o fundo longe do cartão fica branco: \(far)")
        #expect(below.red < far.red - 0.01, "abaixo do cartão: \(below); longe: \(far)")
    }

    /// O texto principal do sistema (`labelColor`, preto ou branco translúcido) já composto sobre o papel. Com Aumentar
    /// Contraste o sistema deixa o texto mais opaco; usar o comum ali é a conta mais exigente.
    private static func primaryText(over paper: PaletteRGB, dark: Bool) -> PaletteRGB {
        var label = NSColor.labelColor
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            label = NSColor.labelColor.usingColorSpace(.sRGB) ?? .labelColor
        }
        let ink = PaletteRGB(label.redComponent, label.greenComponent, label.blueComponent)
        return paper.mixed(with: ink, fraction: label.alphaComponent)
    }

    /// A cor resolvida numa aparência, em sRGB.
    private static func resolved(_ color: Color, in appearance: NSAppearance.Name) -> NSColor {
        var result = NSColor.clear
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            result = NSColor(color).usingColorSpace(.sRGB) ?? .clear
        }
        return result
    }
}
