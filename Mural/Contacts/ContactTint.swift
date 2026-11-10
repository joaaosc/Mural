import Foundation

/// A cor de uma pessoa: sai do NOME, sempre a mesma para o mesmo nome, e é ajustada para o branco do monograma e os ícones
/// coloridos ficarem legíveis no claro e no escuro. Tudo puro (sem SwiftUI), para o teste conferir a estabilidade e o contraste
/// sem depender da tela.
nonisolated struct ContactTint: Equatable {
    /// Um componente sRGB de 0 a 1.
    nonisolated struct RGB: Equatable {
        var red: Double
        var green: Double
        var blue: Double

        /// Luminância relativa (WCAG): os componentes sRGB passam para linear antes da soma ponderada.
        var luminance: Double {
            func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        /// Contraste WCAG com outra cor (de 1 a 21).
        func contrast(with other: RGB) -> Double {
            let (high, low) = (max(luminance, other.luminance), min(luminance, other.luminance))
            return (high + 0.05) / (low + 0.05)
        }

        static let white = RGB(red: 1, green: 1, blue: 1)
        /// O papel claro e o escuro, como referência para o contraste dos ícones coloridos (as paletas variam pouco).
        static let lightPaper = RGB(red: 0.98, green: 0.98, blue: 0.97)
        static let darkPaper = RGB(red: 0.17, green: 0.17, blue: 0.18)

        /// HSB (matiz de 0 a 1) para sRGB.
        init(hue: Double, saturation: Double, brightness: Double) {
            let sector = (hue - hue.rounded(.down)) * 6
            let index = Int(sector) % 6
            let fraction = sector - Double(Int(sector))
            let low = brightness * (1 - saturation)
            let falling = brightness * (1 - saturation * fraction)
            let rising = brightness * (1 - saturation * (1 - fraction))
            let components: (Double, Double, Double)
            switch index {
            case 0: components = (brightness, rising, low)
            case 1: components = (falling, brightness, low)
            case 2: components = (low, brightness, rising)
            case 3: components = (low, falling, brightness)
            case 4: components = (rising, low, brightness)
            default: components = (brightness, low, falling)
            }
            self.init(red: components.0, green: components.1, blue: components.2)
        }

        init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }
    }

    /// Contraste mínimo do branco sobre o degradê do monograma e dos ícones sobre o papel: o piso da WCAG para texto grande e
    /// para ícones é 3:1; os ícones daqui são pequenos e vão um pouco acima.
    static let monogramContrast = 3.2
    static let accentContrast = 4.5

    /// Os matizes, escolhidos a dedo: espaçados o bastante para duas pessoas parecerem diferentes e sem o verde-limão, que sobre
    /// branco não se lê.
    static let hues: [Double] = [0.00, 0.05, 0.09, 0.13, 0.30, 0.40, 0.48, 0.55, 0.61, 0.69, 0.77, 0.90]

    /// Índice em `hues`.
    let index: Int

    /// A cor do nome. O nome é comparado sem diferença de maiúsculas e acentos, e a conta (FNV-1a sobre os bytes) não usa
    /// `hashValue`, que muda a cada execução.
    init(name: String) {
        let folded = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in folded.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        self.init(index: Int(hash % UInt64(Self.hues.count)))
    }

    /// Direto pelo índice (os testes varrem todos os matizes).
    init(index: Int) {
        self.index = index
    }

    var hue: Double { Self.hues[index] }

    /// Os dois extremos do degradê do monograma (de cima para baixo). Escurecem até o branco ter `monogramContrast`.
    func monogram(dark: Bool) -> (top: RGB, bottom: RGB) {
        let top = fitted(saturation: dark ? 0.46 : 0.50, brightness: dark ? 0.66 : 0.82, against: .white, minimum: Self.monogramContrast)
        let bottom = fitted(saturation: dark ? 0.62 : 0.68, brightness: dark ? 0.50 : 0.66, against: .white, minimum: Self.monogramContrast)
        return (top, bottom)
    }

    /// A cor dos ícones e do texto colorido sobre o papel: escura no claro e clara no escuro, com `accentContrast` sobre ele.
    func accent(dark: Bool) -> RGB {
        if dark {
            return lightened(saturation: 0.45, against: .darkPaper, minimum: Self.accentContrast)
        }
        return fitted(saturation: 0.72, brightness: 0.70, against: .lightPaper, minimum: Self.accentContrast)
    }

    // MARK: Interno

    /// Escurece (menos brilho) até a cor ter o contraste mínimo com `reference`.
    private func fitted(saturation: Double, brightness: Double, against reference: RGB, minimum: Double) -> RGB {
        var value = brightness
        var color = RGB(hue: hue, saturation: saturation, brightness: value)
        while color.contrast(with: reference) < minimum, value > 0.1 {
            value -= 0.02
            color = RGB(hue: hue, saturation: saturation, brightness: value)
        }
        return color
    }

    /// Clareia (mais brilho) até a cor ter o contraste mínimo com `reference`.
    private func lightened(saturation: Double, against reference: RGB, minimum: Double) -> RGB {
        var value = 0.6
        var color = RGB(hue: hue, saturation: saturation, brightness: value)
        while color.contrast(with: reference) < minimum, value < 1 {
            value += 0.02
            color = RGB(hue: hue, saturation: saturation, brightness: min(value, 1))
        }
        return color
    }
}
