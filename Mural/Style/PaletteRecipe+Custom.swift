import Foundation

/// O que só o tema próprio pede da receita: as faixas dos três números, o valor de partida, o ajuste de números que vêm de
/// fora (preferências, controles) e a marca que vai no nome da capa.
nonisolated extension PaletteRecipe {
    /// A saturação do tema próprio vai até 0,6: as paletas prontas chegam a 0,55, e acima disso o mural fica berrante.
    static let customSaturationRange: ClosedRange<Double> = 0...0.6
    static let customDepthRange: ClosedRange<Double> = 0...1

    /// A receita do tema próprio enquanto a pessoa não escolhe uma (um verde, que as paletas prontas deixam livre).
    static let customDefault = PaletteRecipe(hue: 120, saturation: 0.30, depth: 0.30)

    /// A receita ajustada ao que o tema próprio aceita: matiz em graus inteiros de 0 a 359 (360 dá a volta), saturação e
    /// profundidade em centésimos dentro das faixas. É o que a pessoa vê e ouve ("matiz 265 graus, saturação 35 por cento"),
    /// e deixa a receita e a marca da capa na mesma correspondência: uma receita, uma marca. Número que não é número
    /// (`nan`, infinito) vira a receita de partida.
    var normalizedForCustomTheme: PaletteRecipe {
        guard hue.isFinite, saturation.isFinite, depth.isFinite else { return .customDefault }
        let wholeHue = hue.rounded().truncatingRemainder(dividingBy: 360)
        return PaletteRecipe(
            hue: wholeHue < 0 ? wholeHue + 360 : wholeHue,
            saturation: Self.hundredths(saturation, in: Self.customSaturationRange),
            depth: Self.hundredths(depth, in: Self.customDepthRange))
    }

    private static func hundredths(_ value: Double, in range: ClosedRange<Double>) -> Double {
        min(max((value * 100).rounded() / 100, range.lowerBound), range.upperBound)
    }

    /// Os três números como vão para as preferências: `[matiz, saturação, profundidade]`.
    var storedValues: [Double] { [hue, saturation, depth] }

    /// Lê o que as preferências guardaram. Leitura tolerante: número fora da faixa é ajustado; o que não for uma lista de
    /// três números (outro tipo, tamanho errado, texto no lugar de número) vale a receita de partida.
    static func custom(fromStored value: Any?) -> PaletteRecipe {
        guard let list = value as? [Any], list.count == 3 else { return .customDefault }
        let numbers = list.compactMap { ($0 as? NSNumber)?.doubleValue }
        guard numbers.count == 3 else { return .customDefault }
        return PaletteRecipe(hue: numbers[0], saturation: numbers[1], depth: numbers[2]).normalizedForCustomTheme
    }

    /// O tamanho da marca da capa, em letras.
    private static let coverMarkLength = 5

    /// A marca da receita no nome do arquivo de capa (`BoardCoverFiles` só aceita letras minúsculas na variante): cinco
    /// letras de `a` a `z` que codificam o matiz (360), a saturação (101 centésimos) e a profundidade (101 centésimos).
    /// Os 3 672 360 valores cabem nas 26^5 = 11 881 376 combinações, então receitas diferentes nunca dão a mesma marca.
    var coverMark: String {
        let recipe = normalizedForCustomTheme
        var number =
            (Int(recipe.hue) * 101 + Int((recipe.saturation * 100).rounded())) * 101 + Int((recipe.depth * 100).rounded())
        var letters: [UInt8] = []
        for _ in 0..<Self.coverMarkLength {
            letters.append(UInt8(ascii: "a") + UInt8(number % 26))
            number /= 26
        }
        return String(decoding: letters.reversed(), as: UTF8.self)
    }
}
