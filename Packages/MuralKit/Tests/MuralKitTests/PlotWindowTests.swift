import Foundation
import Testing

@testable import MuralKit

@Suite("Janela da função")
struct PlotWindowTests {
    @Test("A altura sugerida mostra a curva inteira, com folga, e não se deixa levar por um salto")
    func height() throws {
        let sine = try #require(PlotSnapshot(expressions: ["3*sin(x)"]).suggestedVertical())
        #expect(sine.minimum < -3 && sine.minimum > -4 && sine.maximum > 3 && sine.maximum < 4)
        let square = try #require(PlotSnapshot(expressions: ["x^2"]).suggestedVertical())
        #expect(square.maximum >= 100 && square.minimum <= 0)
        let inverse = try #require(PlotSnapshot(expressions: ["1/x"]).suggestedVertical())
        #expect(inverse.maximum < 10 && inverse.maximum > 0.5 && inverse.minimum > -10)
        // A segunda curva entra na conta.
        let both = try #require(PlotSnapshot(expressions: ["sin(x)", "20"]).suggestedVertical())
        #expect(both.maximum > 20 && both.minimum < -1)
        let flat = try #require(PlotSnapshot(expressions: ["7"]).suggestedVertical())
        #expect(flat.minimum < 7 && flat.maximum > 7)
        // Janela horizontal extrema (`[0, 1e308]`): dividir antes de multiplicar evita overflow das amostras (A7).
        let huge = try #require(PlotSnapshot(expressions: ["x/1e308"], horizontal: .init(minimum: 0, maximum: 1e308)).suggestedVertical())
        #expect(huge.minimum <= 0 && huge.maximum >= 1)
    }

    @Test("Sem nenhum valor na janela não há altura; números enormes não travam", arguments: ["sqrt(-1-x^2)", "1/0", "(", "1e308*x"])
    func noHeight(expression: String) {
        #expect(PlotSnapshot(expressions: [expression]).suggestedVertical()?.isValid != false)
        if expression != "1e308*x" { #expect(PlotSnapshot(expressions: [expression]).suggestedVertical() == nil) }
    }

    @Test("O controle para em números curtos e nunca sai da faixa")
    func steps() {
        let range = PlotSnapshot.Interval(minimum: -5, maximum: 5)
        #expect(PlotSnapshot.stepped(2.3047, in: range) == 2.3)
        #expect(PlotSnapshot.stepped(0.012345, in: .init(minimum: 0, maximum: 0.1)) == 0.012)
        #expect(PlotSnapshot.stepped(12_345, in: .init(minimum: 0, maximum: 100_000)) == 12_000)
        #expect(PlotSnapshot.stepped(0.33, in: .init(minimum: 0.33, maximum: 10)) == 0.33)
        #expect(PlotSnapshot.stepped(5e-324, in: .init(minimum: 0, maximum: 5e-324)).isFinite)
    }

    @Test("A função que se cria já desenha e tem o que arrastar")
    func starter() {
        #expect(PlotSnapshot.starter.isValid && PlotSnapshot.starter.controls.map(\.name) == ["a", "b"])
        #expect(PlotSnapshot.starter.controls.map(\.value) == [2, 1] && PlotSnapshot.starter.suggestedVertical() != nil)
    }
}
