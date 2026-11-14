import Foundation
import Testing

@testable import Mural

/// O campo numérico do tema próprio: o que a pessoa digita vira um valor arredondado e dentro da faixa do controle, e o
/// que não é número não muda nada.
@Suite("Campo numérico do tema próprio")
@MainActor
struct CustomThemeValueFieldTests {
    private let brazil = Locale(identifier: "pt_BR")

    private func hue(_ text: String) -> Double? {
        CustomThemeValueField.value(typed: text, scale: 1, unit: "°", in: 0...359, locale: brazil)
    }

    private func saturation(_ text: String) -> Double? {
        CustomThemeValueField.value(
            typed: text, scale: 100, unit: "%", in: PaletteRecipe.customSaturationRange, locale: brazil)
    }

    @Test("O número vale com ou sem a unidade e com espaços em volta")
    func acceptsTheUnitAndSpaces() {
        #expect(hue("184") == 184)
        #expect(hue("184°") == 184)
        #expect(hue(" 184 ° ") == 184)
        #expect(saturation("35%") == 0.35)
        #expect(saturation("35") == 0.35)
    }

    @Test("Valor fora da faixa é preso à borda dela, e o negativo vai ao mínimo")
    func clampsToTheRange() {
        #expect(hue("400") == 359)
        #expect(hue("-20") == 0)
        #expect(saturation("95") == PaletteRecipe.customSaturationRange.upperBound)
    }

    @Test("Número com vírgula é arredondado para a unidade inteira do campo")
    func roundsToWholeUnits() {
        #expect(hue("12,6") == 13)
        #expect(saturation("34,4%") == 0.34)
    }

    @Test("Texto que não é número não dá valor", arguments: ["", "abc", "°", "%"])
    func rejectsWhatIsNotANumber(text: String) {
        #expect(hue(text) == nil)
        #expect(saturation(text) == nil)
    }

    @Test("O texto mostrado é o número inteiro com a unidade")
    func showsWholeNumberAndUnit() {
        #expect(CustomThemeValueField.shown(183.6, scale: 1, unit: "°") == "184°")
        #expect(CustomThemeValueField.shown(0.35, scale: 100, unit: "%") == "35%")
    }
}
