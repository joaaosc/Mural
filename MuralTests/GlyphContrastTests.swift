import Foundation
import Testing

@testable import Mural

/// O símbolo sobre uma cor de fundo: branco só quando passa de 3:1, escuro nos fundos claros (amarelo, laranja, verde).
@Suite("Contraste do símbolo sobre a cor")
@MainActor
struct GlyphContrastTests {
    /// sRGB (0 a 1) para linear, como a WCAG pede.
    private static func linear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func prefersDark(red: Double, green: Double, blue: Double) -> Bool {
        GlyphContrast.prefersDarkGlyph(linearRed: linear(red), linearGreen: linear(green), linearBlue: linear(blue))
    }

    @Test("Amarelo, laranja e verde claros pedem o símbolo escuro")
    func lightBackgroundsGetDarkGlyph() {
        #expect(Self.prefersDark(red: 1, green: 0.8, blue: 0))  // amarelo do sistema
        #expect(Self.prefersDark(red: 1, green: 0.58, blue: 0))  // laranja do sistema
        #expect(Self.prefersDark(red: 0.2, green: 0.78, blue: 0.35))  // verde do sistema
        #expect(Self.prefersDark(red: 1, green: 1, blue: 1))
    }

    @Test("Azul, vermelho, roxo, cinza e preto ficam com o símbolo branco")
    func darkBackgroundsKeepWhiteGlyph() {
        #expect(!Self.prefersDark(red: 0, green: 0.48, blue: 1))  // azul
        #expect(!Self.prefersDark(red: 1, green: 0.23, blue: 0.19))  // vermelho
        #expect(!Self.prefersDark(red: 0.69, green: 0.32, blue: 0.87))  // roxo
        #expect(!Self.prefersDark(red: 0.56, green: 0.56, blue: 0.58))  // cinza
        #expect(!Self.prefersDark(red: 0, green: 0, blue: 0))
    }

    @Test("O limite é o contraste de 3:1 do branco, na luminância de 0,3")
    func thresholdIsThreeToOne() {
        // 1,05 / (0,29 + 0,05) = 3,09 e 1,05 / (0,31 + 0,05) = 2,92.
        #expect(!GlyphContrast.prefersDarkGlyph(linearRed: 0.29, linearGreen: 0.29, linearBlue: 0.29))
        #expect(GlyphContrast.prefersDarkGlyph(linearRed: 0.31, linearGreen: 0.31, linearBlue: 0.31))
    }

    @Test("A luminância pesa o verde mais que o vermelho e o azul")
    func luminanceWeights() {
        #expect(GlyphContrast.luminance(linearRed: 1, linearGreen: 0, linearBlue: 0) == 0.2126)
        #expect(GlyphContrast.luminance(linearRed: 0, linearGreen: 1, linearBlue: 0) == 0.7152)
        #expect(GlyphContrast.luminance(linearRed: 0, linearGreen: 0, linearBlue: 1) == 0.0722)
    }
}
