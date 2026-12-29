import Foundation
import NumberKit
import Testing

@Suite("Equação da tendência")
struct TrendEquationTests {
    private static let portuguese = Locale(identifier: "pt_BR")

    private func equation(_ model: Trend.Model, _ points: [(x: Double, y: Double)]) throws -> String {
        try Trend(model, points: points).equation(locale: Self.portuguese)
    }

    @Test("Sai como se escreve no caderno: maior grau primeiro, sinal entre os termos e sem 1 na frente do x")
    func reads() throws {
        #expect(try equation(.polynomial(degree: 1), [(0, 3), (1, 5.5), (2, 8)]) == "y = 2,5·x + 3")
        #expect(try equation(.polynomial(degree: 1), [(0, -3), (1, -4), (2, -5)]) == "y = −x − 3")
        #expect(try equation(.polynomial(degree: 2), [(-1, 6), (0, 1), (1, 0), (2, 3)]) == "y = 2·x² − 3·x + 1")
        #expect(try equation(.polynomial(degree: 1), [(1, 0), (2, 0), (3, 0)]) == "y = 0")
        #expect(try equation(.polynomial(degree: 1), [(0, 0), (1, 2e-7), (2, 4e-7)]) == "y = 2×10⁻⁷·x")
        // Os pontos são simétricos: o termo de x² é zero, e a conta deixa ali uma sobra de 10⁻¹⁸.
        let symmetric: [(x: Double, y: Double)] = [(1, 2.4), (2, 5.2), (3, 6.4), (4, 9.2), (5, 10.4), (6, 13.2), (7, 14.4), (8, 17.2)]
        #expect(try equation(.polynomial(degree: 2), symmetric) == "y = 2,0381·x + 0,628571")
        #expect(try equation(.power, [(1, 3), (2, 0.75), (4, 0.1875)]) == "y = 3·x^(−2)")
    }

    @Test(
        "Quem copia a equação chega aos valores da curva desenhada, com X perto ou longe do zero",
        arguments: [Trend.Model.polynomial(degree: 1), .polynomial(degree: 2), .polynomial(degree: 4), .exponential, .power, .logarithmic],
        [0.0, 9, 2_010, 1e-6])
    func givesTheCurve(model: Trend.Model, start: Double) throws {
        let step = start == 1e-6 ? 1e-6 : 1.0
        let points = (1...12).map { index -> (x: Double, y: Double) in
            let t = Double(index)
            return (start + t * step, 40 + 3 * t + sin(t * 1.7) * 5 + t * t * 0.4)
        }
        let trend: Trend
        do {
            trend = try Trend(model, points: points)
        } catch {
            // Recusar é permitido só longe do zero; mostrar uma equação que não dá a curva, nunca.
            #expect(error == .notComputable && start == 2_010)
            return
        }
        var text = trend.equation(locale: Self.portuguese).replacing("y = ", with: "").replacing("−", with: "-")
        let digits = Array("⁰¹²³⁴⁵⁶⁷⁸⁹")
        text = text.replacing(/[⁻⁰¹²³⁴⁵⁶⁷⁸⁹]+/) { match in
            "^(" + match.output.map { $0 == "⁻" ? "-" : String(digits.firstIndex(of: $0) ?? 0) }.joined() + ")"
        }
        let expression = try MathExpression(text)
        let spread = (points.map(\.y).max() ?? 0) - (points.map(\.y).min() ?? 0)
        for point in points {
            #expect(abs(expression.evaluate([point.x]) - trend.value(at: point.x)) < spread * 0.002, "\(text)")
        }
    }

    @Test("Avisa quando a curva só passa por tudo porque há poucos pontos")
    func warnsAboutFewPoints() throws {
        #expect(try Trend(.polynomial(degree: 2), points: [(1, 1), (2, 5), (3, 2)]).isExact)
        #expect(try !Trend(.polynomial(degree: 2), points: [(1, 1), (2, 5), (3, 2), (4, 4)]).isExact)
        #expect(try Trend(.exponential, points: [(1, 1), (2, 5)]).isExact)
    }

    @Test(
        "Deslocamento com 16 algarismos: a equação escrita acompanha exatamente a curva (A3)",
        arguments: [1_000_000_000_000_002.0, -1_000_000_000_000_002.0])
    func largeOffsetEquationMatchesCurve(x0: Double) throws {
        let points = (0...4).map { (x: x0 + Double($0), y: Double($0 * $0 + 1)) }
        let trend = try Trend(.polynomial(degree: 2), points: points)
        var text = trend.equation(locale: Self.portuguese).replacing("y = ", with: "").replacing("−", with: "-")
        let digits = Array("⁰¹²³⁴⁵⁶⁷⁸⁹")
        text = text.replacing(/[⁻⁰¹²³⁴⁵⁶⁷⁸⁹]+/) { match in
            "^(" + match.output.map { $0 == "⁻" ? "-" : String(digits.firstIndex(of: $0) ?? 0) }.joined() + ")"
        }
        let expression = try MathExpression(text)
        for point in points {
            let evaluated = expression.evaluate([point.x])
            #expect(abs(evaluated - trend.value(at: point.x)) < 1e-6, "\(text) deu \(evaluated) em \(point.x)")
            #expect(abs(evaluated - point.y) < 1e-6, "\(text) deu \(evaluated) em vez de \(point.y)")
        }
    }
}
