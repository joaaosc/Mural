import SwiftUI

/// Escolhe se o símbolo sobre um fundo colorido é branco ou escuro. O amarelo, o laranja e o verde do sistema são claros demais
/// para o branco (menos de 3:1, o piso da WCAG 1.4.11 para ícones); o azul, o vermelho, o roxo e o cinza aguentam o branco.
/// A conta é pura, sobre a luminância relativa, para o teste não depender da tela nem da aparência.
enum GlyphContrast {
    /// Contraste mínimo de um símbolo contra o fundo.
    static let minimumContrast = 3.0

    /// Luminância relativa (WCAG) a partir dos componentes em sRGB LINEAR, de 0 a 1.
    static func luminance(linearRed: Double, linearGreen: Double, linearBlue: Double) -> Double {
        0.2126 * linearRed + 0.7152 * linearGreen + 0.0722 * linearBlue
    }

    /// `true` quando o branco ficaria abaixo do piso de contraste sobre esse fundo. Com o branco abaixo de 3:1 a luminância passa
    /// de 0,3, e aí o escuro sempre dá mais de 7:1.
    static func prefersDarkGlyph(linearRed: Double, linearGreen: Double, linearBlue: Double) -> Bool {
        let backgroundLuminance = luminance(linearRed: linearRed, linearGreen: linearGreen, linearBlue: linearBlue)
        return 1.05 / (backgroundLuminance + 0.05) < minimumContrast
    }

    /// O símbolo escuro: preto um pouco aberto, para não pesar sobre o amarelo.
    static let darkGlyph = Color.black.opacity(0.8)
}

extension View {
    /// Pinta o símbolo de branco ou de escuro, o que se ler melhor sobre `background` na aparência atual.
    func glyphColor(on background: Color) -> some View {
        modifier(GlyphColorModifier(background: background))
    }
}

private struct GlyphColorModifier: ViewModifier {
    let background: Color
    /// A cor do sistema muda com o claro e o escuro: resolve-se no ambiente da view.
    @Environment(\.self) private var environment

    func body(content: Content) -> some View {
        let resolved = background.resolve(in: environment)
        let dark = GlyphContrast.prefersDarkGlyph(
            linearRed: Double(resolved.linearRed), linearGreen: Double(resolved.linearGreen), linearBlue: Double(resolved.linearBlue))
        content.foregroundStyle(dark ? GlyphContrast.darkGlyph : Color.white)
    }
}
