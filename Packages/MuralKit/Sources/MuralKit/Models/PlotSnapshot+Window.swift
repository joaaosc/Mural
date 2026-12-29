import Foundation
import NumberKit

extension PlotSnapshot {
    /// Uma função nova já com o que arrastar.
    public static let starter = PlotSnapshot(
        expressions: ["a*sin(b*x)"],
        controls: [
            Control(name: "a", value: 2, range: Interval(minimum: 0, maximum: 5)),
            Control(name: "b", value: 1, range: Interval(minimum: 0, maximum: 5)),
        ])

    /// A altura que mostra as curvas, quando a pessoa não escolheu uma. Perto de um salto (`1/x`, `tan(x)`) os valores disparam: ali
    /// valem os do meio, para o resto da curva não virar uma linha reta. `nil` se nenhuma curva tem valor nesta janela.
    public func suggestedVertical() -> Interval? {
        var low = Double.infinity
        var high = -Double.infinity
        // Divide antes de multiplicar pelo índice: em `[0, 1e308]`, `(max - min) * i` estourava para infinito a partir da 2ª amostra.
        let step = (horizontal.maximum - horizontal.minimum) / 400
        for function in expressions.compactMap(function) {
            let values = (0...400).map { index in
                function(index == 400 ? horizontal.maximum : horizontal.minimum + step * Double(index))
            }
            .filter(\.isFinite).sorted()
            guard let first = values.first, let last = values.last else { continue }
            let (inner, outer) = (values[values.count / 20], values[values.count - 1 - values.count / 20])
            let soars = last - first > 6 * (outer - inner) && outer > inner
            low = min(low, soars ? inner : first)
            high = max(high, soars ? outer : last)
        }
        guard low <= high, (high - low).isFinite else { return nil }
        // Uma reta deitada também precisa de altura.
        let slack = high > low ? (high - low) * 0.08 : max(1, abs(high) * 0.5)
        let interval = Interval(minimum: low - slack, maximum: high + slack)
        return interval.isValid ? interval : nil
    }

    /// O valor arredondado para o passo do controle: arrastar para em `2,3`, e não em `2,3047`.
    public static func stepped(_ value: Double, in range: Interval) -> Double {
        let power = (log10((range.maximum - range.minimum) / 100)).rounded(.down)
        guard value.isFinite, power.isFinite else { return value }
        // Dividir por 10ⁿ inteiro: `23 × 0,1` daria 2,3000000000000003.
        let scale = pow(10, abs(power))
        let rounded = power < 0 ? (value * scale).rounded() / scale : (value / scale).rounded() * scale
        return rounded.isFinite ? min(max(rounded, range.minimum), range.maximum) : value
    }
}
