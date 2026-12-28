import Foundation
import NumberKit

/// O conteúdo de um cartão de função (`ItemKind.plot`): as contas digitadas, os controles que elas usam e a janela do gráfico.
///
/// Guarda o texto das contas, e não os pontos: o desenho sai de novo a cada mudança de controle. Também pode ficar por cima dos pontos
/// de uma tabela (`TableSnapshot.Chart.overlay`).
public struct PlotSnapshot: Codable, Hashable, Sendable {
    public static let maximumExpressions = 6
    public static let maximumControls = 12
    /// O nome do eixo horizontal nas contas; os outros nomes viram controles.
    public static let horizontalName = "x"

    /// Um valor que a pessoa muda arrastando, como o `a` de `a*sin(x)`.
    public struct Control: Codable, Hashable, Sendable {
        public var name: String
        public var value: Double
        public var range: Interval

        public init(name: String, value: Double = 1, range: Interval = Interval(minimum: -5, maximum: 5)) {
            self.name = name
            self.value = value
            self.range = range
        }
    }

    public struct Interval: Codable, Hashable, Sendable {
        public var minimum: Double
        public var maximum: Double

        public init(minimum: Double, maximum: Double) {
            self.minimum = minimum
            self.maximum = maximum
        }

        /// A distância também precisa caber num número: o controle deslizante e o eixo dividem por ela.
        public var isValid: Bool { minimum < maximum && (maximum - minimum).isFinite }
    }

    public var expressions: [String]
    public private(set) var controls: [Control]
    public var horizontal: Interval
    /// `nil` deixa a altura com o sistema.
    public var vertical: Interval?

    public init(
        expressions: [String], controls: [Control] = [], horizontal: Interval = Interval(minimum: -10, maximum: 10),
        vertical: Interval? = nil
    ) {
        self.expressions = expressions
        self.controls = controls
        self.horizontal = horizontal
        self.vertical = vertical
        updateControls()
    }

    /// Um controle para cada nome que as contas usam: os que já existem mantêm o valor e os que ninguém usa mais saem. Com uma conta
    /// ilegível (a pessoa está no meio da digitação) nenhum sai, para o valor dele não se perder.
    public mutating func updateControls() {
        let parsed = expressions.map { try? MathExpression($0) }
        var names: [String] = []
        for name in parsed.compactMap({ $0?.variables }).joined() where name != Self.horizontalName && !names.contains(name) {
            names.append(name)
        }
        let kept = Dictionary(controls.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let unused = parsed.contains(nil) ? controls.filter { !names.contains($0.name) } : []
        controls = Array((names.map { kept[$0] ?? Control(name: $0) } + unused).prefix(Self.maximumControls))
    }

    /// Muda o valor de um controle, dentro da faixa dele.
    public mutating func setValue(_ value: Double, of name: String) {
        guard value.isFinite, let index = controls.firstIndex(where: { $0.name == name }) else { return }
        controls[index].value = min(max(value, controls[index].range.minimum), controls[index].range.maximum)
    }

    /// Muda a faixa de um controle e traz o valor para dentro dela.
    public mutating func setRange(_ range: Interval, of name: String) {
        guard range.isValid, let index = controls.firstIndex(where: { $0.name == name }) else { return }
        controls[index].range = range
        setValue(controls[index].value, of: name)
    }

    /// A conta pronta para desenhar, com os valores atuais dos controles. `nil` quando não se lê ou quando passou do limite de controles:
    /// um nome sem valor daria uma curva vazia sem explicação.
    public func function(_ expression: String) -> (@Sendable (Double) -> Double)? {
        guard let parsed = try? MathExpression(expression) else { return nil }
        var values: [Double] = []
        for name in parsed.variables {
            if name == Self.horizontalName {
                values.append(0)
            } else if let control = controls.first(where: { $0.name == name }) {
                values.append(control.value)
            } else {
                return nil
            }
        }
        guard let index = parsed.variables.firstIndex(of: Self.horizontalName) else {
            let constant = parsed.evaluate(values)
            return { _ in constant }
        }
        return { [values] x in
            var values = values
            values[index] = x
            return parsed.evaluate(values)
        }
    }

    /// Se respeita os limites; quem recebe de fora recusa o cartão quando não. Uma conta ilegível não invalida: a pessoa pode ter parado
    /// no meio, e o cartão mostra o motivo.
    public var isValid: Bool {
        (1...Self.maximumExpressions).contains(expressions.count)
            && expressions.allSatisfy { $0.utf8.count <= MathExpression.maximumBytes }
            && controls.count <= Self.maximumControls && Set(controls.map(\.name)).count == controls.count
            && controls.allSatisfy {
                $0.name.utf8.count <= MathExpression.maximumBytes && $0.range.isValid
                    && ($0.range.minimum...$0.range.maximum).contains($0.value)
            }
            && horizontal.isValid && vertical?.isValid != false
    }
}
