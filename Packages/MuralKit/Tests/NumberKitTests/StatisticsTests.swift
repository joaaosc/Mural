import Foundation
import NumberKit
import Testing

/// Conferência com os dados de referência do NIST (StRD, domínio público): https://www.itl.nist.gov/div898/strd/
@Suite("Resumo e tendência")
struct StatisticsTests {
    /// Diferença em relação ao valor certo, proporcional a ele.
    private func error(_ value: Double?, _ certified: Double) -> Double {
        guard let value else { return .infinity }
        return abs(value - certified) / abs(certified)
    }

    private func failure(_ model: Trend.Model, _ points: [(x: Double, y: Double)]) -> Trend.Failure? {
        do {
            _ = try Trend(model, points: points)
            return nil
        } catch {
            return error
        }
    }

    // MARK: Resumo

    @Test("NIST Michelson: média e desvio padrão")
    func michelson() throws {
        let summary = try #require(NumberSummary(Self.michelson))
        #expect(summary.count == 100)
        #expect(error(summary.mean, 299.8524) < 1e-14)
        #expect(error(summary.standardDeviation, 0.0790105478190518) < 1e-12)
    }

    @Test("NIST NumAcc3 e NumAcc4: variação pequena em números grandes", arguments: [1_000_000.0, 10_000_000.0])
    func smallVariation(base: Double) throws {
        let numbers = [base + 0.2] + (0..<500).flatMap { _ in [base + 0.1, base + 0.3] }
        let summary = try #require(NumberSummary(numbers))
        #expect(error(summary.mean, base + 0.2) < 1e-15)
        // Os próprios números, guardados em binário, já trazem erro perto de 1e-8 no desvio.
        #expect(error(summary.standardDeviation, 0.1) < 2e-8)
    }

    @Test("Soma, mediana, mínimo e máximo; o que não é número fica de fora")
    func summary() throws {
        let odd = try #require(NumberSummary([3, .nan, -1, 7, .infinity]))
        #expect((odd.count, odd.sum, odd.median, odd.minimum, odd.maximum) == (3, 9, 3, -1, 7))
        #expect(try #require(NumberSummary([4, 1, 3, 2])).median == 2.5)
        let least = Double.leastNonzeroMagnitude
        #expect(NumberSummary([least, least])?.median == least)
        #expect(NumberSummary([-1e308, 1e308, 1.5e308, 1.6e308, -1e308, -1e308])?.median == 0)
        #expect(try #require(NumberSummary([1e16, 1, -1e16])).sum == 1)
        #expect(try #require(NumberSummary([5])).standardDeviation == nil)
        #expect(NumberSummary([]) == nil)
        #expect(NumberSummary([.nan]) == nil)
        #expect(NumberSummary([1e308, 1e308]) == nil)
    }

    @Test("Números minúsculos ou enormes não zeram nem estouram o desvio e o R²", arguments: [1e-200, 1, 1e200])
    func extremeScale(unit: Double) throws {
        #expect(error(try #require(NumberSummary([unit, 2 * unit, 3 * unit])).standardDeviation, unit) < 1e-12)
        let trend = try Trend(.polynomial(degree: 1), points: [(1, unit), (2, 2 * unit), (3, 4 * unit)])
        #expect(error(trend.rSquared, 27.0 / 28) < 1e-12)
    }

    @Test("Cancelamento catastrófico: média e desvio padrão continuam exatos (A1)")
    func catastrophicCancellation() throws {
        for magnitude in [1e16, 1e200] {
            let summary = try #require(NumberSummary([-magnitude, 1, magnitude]))
            #expect(summary.sum == 1)
            #expect(abs(summary.mean - 1.0 / 3) < 1e-14)
            #expect(error(summary.standardDeviation, magnitude) < 1e-12)
        }
        // A média real cai entre dois Double vizinhos (1e16 e 1e16 + 2): o desvio padrão amostral é √2.
        let pair = try #require(NumberSummary([1e16, 1e16 + 2]))
        #expect(abs(try #require(pair.standardDeviation) - 2.0.squareRoot()) < 1e-14)
        let triple = try #require(NumberSummary([1e16, 1e16, 1e16 + 2]))
        #expect(abs(try #require(triple.standardDeviation) - (4.0 / 3).squareRoot()) < 1e-14)
        // Extremos opostos que se cancelam não devem transbordar na soma intermediária.
        let balanced = try #require(NumberSummary([-1e308, -1e308, 1e308, 1e308]))
        #expect(balanced.sum == 0 && balanced.mean == 0)
    }

    /// Os valores certos vêm da mesma conta feita com frações exatas.
    @Test(
        "Perto do maior Double, o desvio padrão não vira zero nem some",
        arguments: [
            ([-0.6e308, -0.6e308, 0.5e308, 0.5e308, 0.5e308], 6.024948132556827e307),
            (Array(repeating: -1e307, count: 10) + Array(repeating: 1e307, count: 11), 1.0235326314383179e307),
            ([-1.5e308, 1.5e308, 1.5e308], 1.7320508075688772e308),
        ] as [([Double], Double)])
    func deviationNearTheLargestDouble(numbers: [Double], certified: Double) throws {
        #expect(error(try #require(NumberSummary(numbers)).standardDeviation, certified) < 1e-12)
    }

    // MARK: Tendência

    @Test("NIST Norris: reta")
    func norris() throws {
        let trend = try Trend(.polynomial(degree: 1), points: Self.norris)
        #expect(error(trend.coefficients[0], -0.262323073774029) < 1e-11)
        #expect(error(trend.coefficients[1], 1.00211681802045) < 1e-13)
        #expect(error(trend.rSquared, 0.999993745883712) < 1e-14)
        #expect(trend.pointCount == 36)
    }

    @Test("NIST Pontius: segundo grau com X até 3 milhões")
    func pontius() throws {
        let trend = try Trend(.polynomial(degree: 2), points: Self.pontius)
        #expect(error(trend.coefficients[0], 0.673565789473684e-3) < 1e-10)
        #expect(error(trend.coefficients[1], 0.732059160401003e-6) < 1e-12)
        #expect(error(trend.coefficients[2], -0.316081871345029e-14) < 1e-10)
        #expect(error(trend.rSquared, 0.999999900178537) < 1e-14)
    }

    /// O NIST soma a `1 + x + … + x^5` um erro escolhido para não mudar os coeficientes, cem vezes maior no 5 que no 4.
    @Test(
        "NIST Wampler 1, 4 e 5: quinto grau", arguments: [(0.0, 1.0, 1e-9), (1, 0.957478440825662, 1e-8), (100, 0.22466892157494e-2, 1e-6)])
    func wampler(noise: Double, rSquared: Double, tolerance: Double) throws {
        let points = Self.wamplerNoise.enumerated().map { index, error in
            let x = Double(index)
            return (x: x, y: 1 + x * (1 + x * (1 + x * (1 + x * (1 + x)))) + noise * error)
        }
        let trend = try Trend(.polynomial(degree: 5), points: points)
        for coefficient in trend.coefficients { #expect(error(coefficient, 1) < tolerance) }
        #expect(error(trend.rSquared, rSquared) < 1e-11)
    }

    /// Valores certos calculados à parte com frações exatas e logaritmos de 50 casas.
    @Test(
        "Exponencial, potência e logarítmica",
        arguments: [
            (Trend.Model.exponential, 1.9852927490841373, 0.4184229489059306, 0.9965694272958549),
            (.power, 2.9198315447024512, 1.4393249781358820, 0.8758468413916444),
            (.logarithmic, -9.0780965617182962, 58.041315250191346, 0.4515566180439634),
        ])
    func curves(model: Trend.Model, a: Double, b: Double, rSquared: Double) throws {
        let trend = try Trend(model, points: [(0.5, 2.1), (1, 2.9), (2, 4.8), (3.5, 9.7), (5, 17), (8, 61), (12, 270)])
        #expect(error(trend.coefficients[0], a) < 1e-12)
        #expect(error(trend.coefficients[1], b) < 1e-12)
        #expect(error(trend.rSquared, rSquared) < 1e-12)
        let expected =
            switch model {
            case .exponential: a * exp(b * 6)
            case .power: a * pow(6, b)
            default: a + b * log(6)
            }
        #expect(error(trend.value(at: 6), expected) < 1e-12)
    }

    /// Com X em anos a equação aberta soma parcelas de bilhões; a curva desenhada não pode herdar esse erro.
    @Test("Anos no eixo X: a curva continua certa", arguments: [(1, 35.003146853146853), (3, 41.432933732933733), (4, 47.736829836829837)])
    func years(degree: Int, in2030: Double) throws {
        let values = [12.1, 13.4, 13.9, 15.2, 17.8, 16.4, 19.9, 22.5, 24.1, 23.8, 27.7, 30.2]
        let trend = try Trend(.polynomial(degree: degree), points: values.enumerated().map { (2015 + Double($0), $1) })
        #expect(error(trend.value(at: 2030), in2030) < 1e-11)
        #expect(error(equation(trend, at: 2030), in2030) < 1e-11)
    }

    /// O R² refeito a partir da curva desenhada, com X amontoado e um ponto longe (um erro de digitação, por exemplo).
    @Test("A curva desenhada é a que o R² descreve", arguments: [7.0, 100, 1_000, 1_000_000, 100_000_000])
    func curveMatchesRSquared(last: Double) throws {
        let points = zip([1, 2, 3, 4, 5, 6, last], [3.0, 1, 4, 1, 5, 9, 2]).map { (x: $0, y: $1) }
        for degree in 1...5 {
            guard let trend = try? Trend(.polynomial(degree: degree), points: points) else { continue }
            let mean = 25.0 / 7
            let left = points.reduce(0) { $0 + pow($1.y - trend.value(at: $1.x), 2) }
            let total = points.reduce(0) { $0 + pow($1.y - mean, 2) }
            #expect(abs(1 - left / total - (try #require(trend.rSquared))) < 1e-9, "grau \(degree)")
            for point in points { #expect(abs(equation(trend, at: point.x) - trend.value(at: point.x)) < 1e-5, "grau \(degree)") }
        }
    }

    /// Valores certos em frações exatas.
    @Test("X amontoado com um ponto longe: quinto grau certo")
    func clusteredX() throws {
        let points = zip([1.0, 2, 3, 4, 5, 6, 100], [3.0, 1, 4, 1, 5, 9, 2]).map { (x: $0, y: $1) }
        let trend = try Trend(.polynomial(degree: 5), points: points)
        #expect(error(trend.rSquared, 0.8397710712552145) < 1e-9)
        #expect(error(trend.value(at: 3), 2.2673876931999693) < 1e-9)
    }

    @Test("Exponencial com anos: a equação mostrada dá os mesmos valores da curva", arguments: [0.5, -0.5])
    func exponentialYears(rate: Double) throws {
        let points = (0..<8).map { (x: 2015 + Double($0), y: 3 * exp(rate * Double($0))) }
        let trend = try Trend(.exponential, points: points)
        #expect(trend.offset == 2015)
        #expect(error(trend.coefficients[0], 3) < 1e-10)
        #expect(error(trend.coefficients[1], rate) < 1e-10)
        #expect(error(trend.value(at: 2016), 3 * exp(rate)) < 1e-10)
    }

    /// A equação como a pessoa a leria na tela.
    private func equation(_ trend: Trend, at x: Double) -> Double {
        trend.coefficients.reversed().reduce(0) { $0 * (x - trend.offset) + $1 }
    }

    @Test("Sem dados que bastem, diz o motivo em vez de inventar uma curva")
    func failures() {
        #expect(failure(.polynomial(degree: 1), []) == .tooFewPoints(needed: 2))
        #expect(failure(.polynomial(degree: 1), [(3, 1), (3, 2), (3, 5)]) == .tooFewPoints(needed: 2))
        #expect(failure(.polynomial(degree: 3), [(1, 1), (2, 2), (3, 5), (.nan, 1)]) == .tooFewPoints(needed: 4))
        #expect(failure(.power, [(0, 1), (2, 2)]) == .needsPositiveX)
        #expect(failure(.logarithmic, [(-1, 1), (2, 2)]) == .needsPositiveX)
        #expect(failure(.exponential, [(1, 0), (2, 2)]) == .needsPositiveY)
        #expect(failure(.polynomial(degree: 0), Self.norris) == .notComputable)
        #expect(failure(.polynomial(degree: 1_000_000_000), Self.norris) == .notComputable)
        #expect(failure(.polynomial(degree: 1), [(1, 1.7e308), (2, 1.7e308), (3, 1e308)]) == .notComputable)
        // O termo de x² não cabe num número: a equação sairia sem ele.
        #expect(failure(.polynomial(degree: 2), [(1e170, 1), (2e170, 4), (3e170, 9), (4e170, 16)]) == .notComputable)
        #expect(failure(.power, [(1e6, 1), (1.1e6, 2_000), (1.2e6, 2_000_000)]) == .notComputable)
    }

    @Test("Todos os Y iguais: reta deitada, sem R²")
    func flat() throws {
        let trend = try Trend(.polynomial(degree: 1), points: [(1, 4), (2, 4), (3, 4)])
        #expect(trend.coefficients == [4, 0])
        #expect(trend.rSquared == nil)
        // 0,1 não é exato em binário: a média de vários deles difere de 0,1 na última casa, e isso não é variação.
        for count in 3...40 {
            let trend = try Trend(.polynomial(degree: 2), points: (0..<count).map { (Double($0) / 7, 0.1) })
            #expect(trend.coefficients == [0.1, 0, 0])
            #expect(trend.rSquared == nil)
        }
    }

    // MARK: Dados do NIST

    private static let norris: [(x: Double, y: Double)] = [
        (0.2, 0.1), (337.4, 338.8), (118.2, 118.1), (884.6, 888), (10.1, 9.2), (226.5, 228.1), (666.3, 668.5), (996.3, 998.5),
        (448.6, 449.1), (777, 778.9), (558.2, 559.2), (0.4, 0.3), (0.6, 0.1), (775.5, 778.1), (666.9, 668.8), (338, 339.3),
        (447.5, 448.9), (11.6, 10.8), (556, 557.7), (228.1, 228.3), (995.8, 998), (887.6, 888.8), (120.2, 119.6), (0.3, 0.3),
        (0.3, 0.6), (556.8, 557.6), (339.1, 339.3), (887.2, 888), (999, 998.5), (779, 778.9), (11.1, 10.2), (118.3, 117.6),
        (229.2, 228.9), (669.1, 668.4), (448.9, 449.2), (0.5, 0.2),
    ]

    private static let pontius: [(x: Double, y: Double)] = [
        (150_000, 0.11019), (300_000, 0.21956), (450_000, 0.32949), (600_000, 0.43899), (750_000, 0.54803), (900_000, 0.65694),
        (1_050_000, 0.76562), (1_200_000, 0.87487), (1_350_000, 0.98292), (1_500_000, 1.09146), (1_650_000, 1.20001),
        (1_800_000, 1.30822), (1_950_000, 1.41599), (2_100_000, 1.52399), (2_250_000, 1.63194), (2_400_000, 1.73947),
        (2_550_000, 1.84646), (2_700_000, 1.95392), (2_850_000, 2.06128), (3_000_000, 2.16844), (150_000, 0.11052), (300_000, 0.22018),
        (450_000, 0.32939), (600_000, 0.43886), (750_000, 0.54798), (900_000, 0.65739), (1_050_000, 0.76596), (1_200_000, 0.87474),
        (1_350_000, 0.983), (1_500_000, 1.0915), (1_650_000, 1.20004), (1_800_000, 1.30818), (1_950_000, 1.41613),
        (2_100_000, 1.52408), (2_250_000, 1.63159), (2_400_000, 1.73965), (2_550_000, 1.84696), (2_700_000, 1.95445),
        (2_850_000, 2.06177), (3_000_000, 2.16829),
    ]

    private static let wamplerNoise: [Double] = [
        75_900, -204_800, 204_800, -204_800, 252_300, -204_800, 204_800, -204_800, 183_800, -204_800, 204_800, -204_800, 183_800,
        -204_800, 204_800, -204_800, 252_300, -204_800, 204_800, -204_800, 75_900,
    ]

    private static let michelson: [Double] = [
        299.85, 299.74, 299.90, 300.07, 299.93, 299.85, 299.95, 299.98, 299.98, 299.88, 300.00, 299.98, 299.93, 299.65, 299.76, 299.81,
        300.00, 300.00, 299.96, 299.96, 299.96, 299.94, 299.96, 299.94, 299.88, 299.80, 299.85, 299.88, 299.90, 299.84, 299.83, 299.79,
        299.81, 299.88, 299.88, 299.83, 299.80, 299.79, 299.76, 299.80, 299.88, 299.88, 299.88, 299.86, 299.72, 299.72, 299.62, 299.86,
        299.97, 299.95, 299.88, 299.91, 299.85, 299.87, 299.84, 299.84, 299.85, 299.84, 299.84, 299.84, 299.89, 299.81, 299.81, 299.82,
        299.80, 299.77, 299.76, 299.74, 299.75, 299.76, 299.91, 299.92, 299.89, 299.86, 299.88, 299.72, 299.84, 299.85, 299.85, 299.78,
        299.89, 299.84, 299.78, 299.81, 299.76, 299.81, 299.79, 299.81, 299.82, 299.85, 299.87, 299.87, 299.81, 299.74, 299.81, 299.94,
        299.95, 299.80, 299.81, 299.87,
    ]
}
