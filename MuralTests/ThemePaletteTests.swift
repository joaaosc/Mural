import AppKit
import Foundation
import Observation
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
                "terracotta", "graphite", "plum", "custom",
            ])
        #expect(Set(ThemePalette.allCases.map(\.title)).count == ThemePalette.allCases.count, "nomes repetidos")
        #expect(ThemePalette.lavender.title == "Lavanda")
        #expect(ThemePalette.plum.title == "Ameixa")
        #expect(ThemePalette.custom.title == "Personalizado")
    }

    @Test("As quatro de sempre continuam desenhadas à mão; as dez novas e o tema próprio saem da receita")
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
            let label = Self.resolved(Theme.cardMetadata, in: appearance.isDark ? .darkAqua : .aqua)
            let ink = PaletteRGB(label.redComponent, label.greenComponent, label.blueComponent)
            let metadata = tones.paper.mixed(with: ink, fraction: label.alphaComponent)
            #expect(PaletteRGB.contrastRatio(metadata, tones.paper) >= 4.5)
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

    // MARK: - Tema próprio

    /// Um aviso de que a Observação disparou; a classe existe porque o `onChange` é `@Sendable`.
    private final class Flag: @unchecked Sendable {
        var isRaised = false
    }

    @Test("Sem nada guardado o tema próprio começa na receita de partida e abrir não escreve nas preferências")
    func customRecipeStartsAtTheDefault() {
        let defaults = makeDefaults()
        let store = ThemeStore(preferences: defaults)
        #expect(store.customRecipe == .customDefault)
        #expect(store.customCoverMark == PaletteRecipe.customDefault.coverMark)
        #expect(defaults.object(forKey: ThemeStore.customRecipeKey) == nil)
    }

    @Test("A receita do tema próprio faz ida e volta nas preferências")
    func customRecipeRoundTrips() {
        let defaults = makeDefaults()
        let recipe = PaletteRecipe(hue: 265, saturation: 0.35, depth: 0.2)
        ThemeStore(preferences: defaults).commitCustomRecipe(recipe)

        #expect(defaults.array(forKey: ThemeStore.customRecipeKey) as? [Double] == [265, 0.35, 0.2])
        let reopened = ThemeStore(preferences: defaults)
        #expect(reopened.customRecipe == recipe)
        #expect(reopened.customCoverMark == recipe.coverMark)
    }

    @Test("A prévia mostra a receita sem gravar e sem mudar a marca da capa; gravar faz as duas coisas")
    func previewDoesNotPersist() {
        let defaults = makeDefaults()
        let store = ThemeStore(preferences: defaults)
        let first = store.customCoverMark
        let recipe = PaletteRecipe(hue: 20, saturation: 0.5, depth: 0.1)

        store.previewCustomRecipe(recipe)
        #expect(store.customRecipe == recipe)
        #expect(store.customCoverMark == first, "as capas não são refeitas a cada passo da prévia")
        #expect(defaults.object(forKey: ThemeStore.customRecipeKey) == nil)
        #expect(ThemeStore(preferences: defaults).customRecipe == .customDefault)

        store.commitCustomRecipe(recipe)
        #expect(store.customCoverMark == recipe.coverMark)
        #expect(ThemeStore(preferences: defaults).customRecipe == recipe)
    }

    @Test(
        "Leitura tolerante: número fora da faixa é ajustado",
        arguments: [
            ([400, 0.9, 2], PaletteRecipe(hue: 40, saturation: 0.6, depth: 1)),
            ([-30, -1, -1], PaletteRecipe(hue: 330, saturation: 0, depth: 0)),
            ([359.6, 0.123, 0.456], PaletteRecipe(hue: 0, saturation: 0.12, depth: 0.46)),
            ([360, 0.6, 1], PaletteRecipe(hue: 0, saturation: 0.6, depth: 1)),
        ] as [([Double], PaletteRecipe)])
    func storedRecipeIsClamped(stored: [Double], expected: PaletteRecipe) {
        let defaults = makeDefaults()
        defaults.set(stored, forKey: ThemeStore.customRecipeKey)
        #expect(ThemeStore(preferences: defaults).customRecipe == expected)
    }

    @Test("Leitura tolerante: o que não é uma lista de três números vale a receita de partida")
    func unreadableStoredRecipeFallsBack() {
        let unreadable: [Any?] = [
            nil, "roxo", 7, [Double](), [1.0, 2.0], [1.0, 2.0, 3.0, 4.0], ["a", "b", "c"], [1.0, "b", 0.2],
            [Double.nan, 0.3, 0.3], [Double.infinity, 0.3, 0.3], ["hue": 1],
        ]
        for value in unreadable {
            #expect(PaletteRecipe.custom(fromStored: value) == .customDefault, "\(String(describing: value))")
        }
        // Inteiros também são números.
        #expect(PaletteRecipe.custom(fromStored: [265, 0, 1]) == PaletteRecipe(hue: 265, saturation: 0, depth: 1))
    }

    @Test("Trocar a receita refaz os tons e as cores do tema próprio e não toca nas outras paletas")
    func changingTheRecipeRebuildsOnlyTheCustomPalette() {
        let store = ThemeStore.shared
        let original = store.customRecipe
        defer { store.previewCustomRecipe(original) }
        let lavender = ThemePalette.lavender.tones(.light)
        let lavenderColor = Self.resolved(ThemePalette.lavender.colors.canvas, in: .aqua)

        let warm = PaletteRecipe(hue: 20, saturation: 0.5, depth: 0)
        let cold = PaletteRecipe(hue: 200, saturation: 0.5, depth: 0)
        store.previewCustomRecipe(warm)
        let warmTones = ThemePalette.custom.tones(.light)
        let warmColor = Self.resolved(ThemePalette.custom.colors.canvas, in: .aqua)
        store.previewCustomRecipe(cold)
        let coldTones = ThemePalette.custom.tones(.light)
        let coldColor = Self.resolved(ThemePalette.custom.colors.canvas, in: .aqua)

        #expect(warmTones == warm.toneSet.light)
        #expect(coldTones == cold.toneSet.light, "o cache não guarda a receita velha")
        #expect(warmTones != coldTones)
        #expect(abs(warmColor.redComponent - warmTones.canvas.red) < 0.002)
        #expect(abs(coldColor.blueComponent - coldTones.canvas.blue) < 0.002)
        #expect(abs(warmColor.redComponent - coldColor.redComponent) > 0.02, "as cores dinâmicas também mudaram")
        #expect(ThemePalette.custom.recipe == cold)

        #expect(ThemePalette.lavender.tones(.light) == lavender)
        #expect(Self.resolved(ThemePalette.lavender.colors.canvas, in: .aqua) == lavenderColor)

        // Voltar a uma receita já vista devolve as cores dela.
        store.previewCustomRecipe(warm)
        #expect(ThemePalette.custom.tones(.light) == warmTones)
    }

    @Test("Quem lê as cores do tema próprio é avisado quando a receita muda, e o tema ativo segue o tema próprio")
    func recipeChangeNotifiesReaders() {
        let store = ThemeStore(preferences: makeDefaults())
        store.activate(boardTheme: ThemePalette.custom.rawValue)
        #expect(store.palette == .custom)

        let flag = Flag()
        withObservationTracking {
            _ = store.colors
        } onChange: {
            flag.isRaised = true
        }
        store.previewCustomRecipe(PaletteRecipe(hue: 20, saturation: 0.5, depth: 0))
        #expect(flag.isRaised, "ler as cores do tema próprio depende da receita")

        // As cores da loja são as do tema próprio dela, e não as de outra loja.
        let resolved = Self.resolved(store.colors.canvas, in: .aqua)
        #expect(abs(resolved.redComponent - store.customRecipe.toneSet.light.canvas.red) < 0.002)
    }

    @Test("Um nome de tema desconhecido continua valendo sem tema próprio, e o nome custom vale como o tema próprio")
    func customNameIsKnownAndOthersAreNot() {
        let store = ThemeStore(preferences: makeDefaults())
        store.activate(boardTheme: "personalizado")
        #expect(store.palette == store.defaultPalette)
        store.activate(boardTheme: "custom")
        #expect(store.palette == .custom)
    }

    @Test("Marca da capa: cinco letras minúsculas, uma por receita, e a mesma para receitas que se ajustam à mesma")
    func coverMarkIdentifiesTheRecipe() {
        var marks = Set<String>()
        var count = 0
        for hue in stride(from: 0.0, to: 360, by: 15) {
            for saturation in stride(from: 0, through: 60, by: 5) {
                for depth in [0.0, 0.25, 0.5, 1] {
                    let mark = PaletteRecipe(hue: hue, saturation: Double(saturation) / 100, depth: depth).coverMark
                    #expect(mark.utf8.count == 5 && mark.utf8.allSatisfy { (97...122).contains($0) }, "\(mark)")
                    marks.insert(mark)
                    count += 1
                }
            }
        }
        #expect(marks.count == count, "receitas diferentes deram a mesma marca")
        #expect(PaletteRecipe(hue: 360, saturation: 0.3, depth: 0).coverMark == PaletteRecipe(hue: 0, saturation: 0.3, depth: 0).coverMark)
        #expect(
            PaletteRecipe(hue: 10.4, saturation: 0.304, depth: 0).coverMark == PaletteRecipe(hue: 10, saturation: 0.3, depth: 0).coverMark)
        // Os extremos cabem nas cinco letras sem repetir.
        #expect(PaletteRecipe(hue: 359, saturation: 0.6, depth: 1).coverMark != PaletteRecipe(hue: 0, saturation: 0, depth: 0).coverMark)
        #expect(PaletteRecipe(hue: 0, saturation: 0, depth: 0).coverMark == "aaaaa")
    }

    @Test("Em toda a grade de receitas o texto tem 4,5:1 sobre o papel e sobre a página, nas quatro aparências")
    func customRecipeGridHasEnoughContrast() {
        for hue in stride(from: 0.0, through: 330, by: 30) {
            for saturation in [0.1, 0.35, 0.55] {
                for depth in [0.0, 0.5, 1] {
                    let recipe = PaletteRecipe(hue: hue, saturation: saturation, depth: depth)
                    let set = recipe.toneSet
                    for appearance in PaletteAppearance.allCases {
                        let tones = set.tones(appearance)
                        let onPaper = PaletteRGB.contrastRatio(Self.primaryText(over: tones.paper, dark: appearance.isDark), tones.paper)
                        let onPage = PaletteRGB.contrastRatio(Self.primaryText(over: tones.page, dark: appearance.isDark), tones.page)
                        let label = "matiz \(hue), saturação \(saturation), profundidade \(depth), \(appearance)"
                        #expect(onPaper >= Self.minimumTextContrast, "papel: \(onPaper); \(label)")
                        #expect(onPage >= Self.minimumTextContrast, "página: \(onPage); \(label)")
                        #expect(
                            PaletteRGB.contrastRatio(tones.paper, tones.canvas) >= Self.minimumPaperContrast,
                            "papel sobre o mural; \(label)")
                    }
                }
            }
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
