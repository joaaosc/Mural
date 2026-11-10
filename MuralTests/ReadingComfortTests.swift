import SwiftUI
import Testing

@testable import Mural

/// Menu "Aa": os valores gravados, o contraste dos papéis, a folha de estilo do livro e a âncora da nota.
@MainActor
@Suite("Conforto de leitura (menu Aa)")
struct ReadingComfortTests {
    private let lightTheme = PaletteRGB(0.98, 0.98, 0.97)

    private func style(
        paper: ReadingPaper = .theme, appearance: PaletteAppearance = .light, font: ReadingFontDesign? = .serif,
        spacing: ReadingLineSpacing? = .normal
    ) -> BookReaderStyle {
        BookReaderStyle(
            look: paper.look(themePaper: lightTheme, appearance: appearance), fontDesign: font, lineSpacing: spacing,
            textScale: 1, pagesPerSpread: 1)
    }

    @Test("As chaves e os valores gravados não mudam de nome: são o que fica nas preferências da pessoa")
    func storedNamesAreStable() {
        #expect(ReadingComfort.fontDesignKey == "readingFontDesign")
        #expect(ReadingComfort.lineSpacingKey == "readingLineSpacing")
        #expect(ReadingComfort.paperKey == "readingPaper")
        #expect(ReadingFontDesign.allCases.map(\.rawValue) == ["serif", "sans"])
        #expect(ReadingLineSpacing.allCases.map(\.rawValue) == ["compact", "normal", "loose"])
        #expect(ReadingPaper.allCases.map(\.rawValue) == ["theme", "sepia", "dark"])
    }

    @Test("O livro tem fonte e entrelinha em chaves próprias, separadas da nota, e o padrão dele é Original")
    func bookPreferencesAreSeparateAndDefaultToOriginal() {
        #expect(ReadingComfort.bookFontKey == "bookReadingFont")
        #expect(ReadingComfort.bookLineSpacingKey == "bookReadingLineSpacing")
        let bookKeys: Set = [ReadingComfort.bookFontKey, ReadingComfort.bookLineSpacingKey]
        #expect(bookKeys.isDisjoint(with: [ReadingComfort.fontDesignKey, ReadingComfort.lineSpacingKey]))
        #expect(BookFont.allCases.map(\.rawValue) == ["original", "serif", "sans"])
        #expect(BookLineSpacing.allCases.map(\.rawValue) == ["original", "compact", "normal", "loose"])
        #expect(BookFont.allCases.first == .original && BookLineSpacing.allCases.first == .original)
        #expect(BookFont.original.design == nil && BookLineSpacing.original.spacing == nil)
        #expect(BookFont.allCases.dropFirst().map(\.design) == ReadingFontDesign.allCases)
        #expect(BookLineSpacing.allCases.dropFirst().map(\.spacing) == ReadingLineSpacing.allCases)
        #expect(BookFont.allCases.map(\.title) == ["Original", "Com serifa", "Sem serifa"])
        #expect(BookLineSpacing.allCases.map(\.title) == ["Original", "Compacta", "Normal", "Ampla"])
    }

    @Test("Em Original o CSS do livro não escreve font-family nem line-height: valem a fonte e a entrelinha da editora")
    func originalTypographyWritesNoFontOrLineHeightRules() {
        let original = style(font: nil, spacing: nil).css
        #expect(!original.contains("font-family"))
        #expect(!original.contains("line-height"))
        // Papel, tinta, colunas e tamanho continuam sendo do app.
        #expect(original.contains("color: rgba(0, 0, 0, 0.86) !important"))
        #expect(original.contains("column-count: 1 !important"))
        #expect(original.contains("font-size: 18px !important"))
        #expect(original.contains("body, body * { color: inherit !important; background-color: transparent !important; }"))
    }

    @Test("Fonte e entrelinha são impostas de forma independente: escolher uma não força a outra")
    func fontAndLineSpacingAreForcedIndependently() {
        let fontOnly = style(font: .serif, spacing: nil).css
        #expect(fontOnly.contains("font-family: \(ReadingFontDesign.serif.cssFamily) !important"))
        #expect(!fontOnly.contains("line-height"))
        let spacingOnly = style(font: nil, spacing: .loose).css
        #expect(spacingOnly.contains("line-height: \(ReadingLineSpacing.loose.cssLineHeight) !important"))
        #expect(!spacingOnly.contains("font-family"), "sem fonte imposta, o código também fica com a fonte da editora")
        #expect(style() != style(font: nil, spacing: nil))
    }

    @Test("O padrão é a nota de antes: com serifa, 5 pt entre as linhas e o papel do tema")
    func defaultsKeepTheNoteAsItWas() {
        let comfort = ReadingComfort()
        #expect(comfort.fontDesign == .serif)
        #expect(comfort.lineSpacing.noteSpacing == 5)
        #expect(comfort.lineSpacing.cssLineHeight == 1.5)
        #expect(comfort.paper == .theme)
    }

    @Test("A entrelinha cresce de passo em passo, na nota e no livro")
    func lineSpacingGrows() {
        let steps = ReadingLineSpacing.allCases
        #expect(steps.map(\.noteSpacing) == steps.map(\.noteSpacing).sorted())
        #expect(steps.map(\.cssLineHeight) == steps.map(\.cssLineHeight).sorted())
        #expect(Set(steps.map(\.noteSpacing)).count == 3)
    }

    @Test("O texto tem ao menos 4,5:1 sobre o papel nos três papéis, no claro, no escuro e com Aumentar Contraste")
    func inkContrastOnEveryPaper() {
        for palette in ThemePalette.allCases {
            for appearance in PaletteAppearance.allCases {
                let themePaper = palette.tones(appearance).paper
                for paper in ReadingPaper.allCases {
                    let ratio = paper.look(themePaper: themePaper, appearance: appearance).contrastRatio
                    #expect(ratio >= 4.5, "\(palette) \(appearance) \(paper): \(ratio)")
                }
            }
        }
    }

    @Test("Sépia e escuro não dependem do esquema do sistema; o tema acompanha")
    func fixedPapersIgnoreTheSystemScheme() {
        for paper in [ReadingPaper.sepia, .dark] {
            let light = paper.look(themePaper: lightTheme, appearance: .light)
            let dark = paper.look(themePaper: .black, appearance: .dark)
            #expect(light == dark)
        }
        #expect(ReadingPaper.sepia.look(themePaper: lightTheme, appearance: .dark).isDark == false)
        #expect(ReadingPaper.dark.look(themePaper: lightTheme, appearance: .light).isDark)
        #expect(ReadingPaper.theme.look(themePaper: lightTheme, appearance: .dark).isDark)
        #expect(ReadingPaper.theme.look(themePaper: lightTheme, appearance: .light).paper == lightTheme)
    }

    @Test("Com o conforto padrão, o CSS do livro mantém a tinta e o papel de antes")
    func defaultCSSKeepsInkAndPaper() {
        let light = style().css
        #expect(light.contains("color: rgba(0, 0, 0, 0.86) !important"))
        #expect(light.contains("background: rgb(250, 250, 247) !important"))
        #expect(light.contains("color-scheme: light"))
        let dark = style(appearance: .dark).css
        #expect(dark.contains("color: rgba(255, 255, 255, 0.86) !important"))
        #expect(dark.contains("color-scheme: dark"))
    }

    @Test("O CSS do livro leva a fonte, a entrelinha e o papel escolhidos; o código continua monoespaçado")
    func cssCarriesTheChoices() {
        for font in ReadingFontDesign.allCases {
            #expect(style(font: font).css.contains("font-family: \(font.cssFamily) !important"))
        }
        for spacing in ReadingLineSpacing.allCases {
            #expect(style(spacing: spacing).css.contains("line-height: \(spacing.cssLineHeight) !important"))
        }
        let sepia = style(paper: .sepia, appearance: .dark).css
        #expect(sepia.contains("color-scheme: light"))
        #expect(sepia.contains("background: rgb(244, 236, 216) !important"))
        #expect(style(paper: .dark).css.contains("color-scheme: dark"))
        #expect(style().css.contains("code, kbd, pre, samp, tt, code *, pre * { font-family: ui-monospace"))
    }

    @Test("Trocar o conforto muda a folha de estilo; o mesmo conforto não")
    func styleChangesOnlyWithTheChoice() {
        #expect(style() == style())
        #expect(style(font: .sans) != style())
        #expect(style(spacing: .loose) != style())
        #expect(style(paper: .sepia) != style())
    }

    @Test("Mudar a fonte ou a entrelinha da nota mantém o mesmo trecho no alto, como mudar a escala")
    func comfortChangeKeepsTheReadingSpot() {
        var anchor = TextScaleAnchor()
        let key = ReadingComfort().noteLayoutKey
        #expect(
            anchor.update(
                scale: 1, columnWidth: 600, layoutKey: key, oldVisibleMinY: 500, oldContentHeight: 2000, newContentHeight: 2000)
                == nil)
        let looser = ReadingComfort(fontDesign: .serif, lineSpacing: .loose, paper: .theme).noteLayoutKey
        #expect(looser != key)
        // A entrelinha mudou, mas o texto ainda não foi refeito: espera.
        #expect(
            anchor.update(
                scale: 1, columnWidth: 600, layoutKey: looser, oldVisibleMinY: 500, oldContentHeight: 2000, newContentHeight: 2000)
                == nil)
        #expect(
            anchor.update(
                scale: 1, columnWidth: 600, layoutKey: looser, oldVisibleMinY: 500, oldContentHeight: 2000, newContentHeight: 2400)
                == 600)
    }

    @Test("Cada combinação de fonte e entrelinha tem uma chave de layout própria")
    func layoutKeysAreDistinct() {
        var keys = Set<Int>()
        for font in ReadingFontDesign.allCases {
            for spacing in ReadingLineSpacing.allCases {
                keys.insert(ReadingComfort(fontDesign: font, lineSpacing: spacing, paper: .theme).noteLayoutKey)
            }
        }
        #expect(keys.count == 6)
    }
}
