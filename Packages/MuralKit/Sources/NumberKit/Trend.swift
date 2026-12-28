import Foundation

/// A curva que melhor acompanha os pontos (mínimos quadrados), com a equação e o R².
public struct Trend: Hashable, Sendable {
    public enum Model: Hashable, Sendable {
        /// Grau 1 é a reta.
        case polynomial(degree: Int)
        /// `y = a·e^(b·x)`
        case exponential
        /// `y = a·x^b`
        case power
        /// `y = a + b·ln(x)`
        case logarithmic
    }

    public enum Failure: Error, Hashable, Sendable {
        /// Faltam pontos com X diferente.
        case tooFewPoints(needed: Int)
        case needsPositiveX
        case needsPositiveY
        /// Grau fora do limite ou números grandes demais para a conta.
        case notComputable
    }

    /// O grau vem gravado no mural, que pode ser de outra pessoa.
    public static let maximumDegree = 5

    public let model: Model
    /// Na ordem da equação: `c0 + c1·x + c2·x²…` no polinômio; `a` e `b` nos outros.
    public let coefficients: [Double]
    /// Nos modelos exponencial e de potência é o da reta em escala logarítmica, como no Excel. `nil` quando todos os Y são iguais.
    public let rSquared: Double?
    /// Quantos pontos entraram. Com um a mais que o grau, a curva passa por todos e o R² não diz nada.
    public let pointCount: Int
    private let line: CenteredPolynomial

    /// Pontos com valor que não é número ficam de fora.
    public init(_ model: Model, points: [(x: Double, y: Double)]) throws(Failure) {
        let points = points.filter { $0.x.isFinite && $0.y.isFinite }
        let usesLogOfX = model == .power || model == .logarithmic
        let usesLogOfY = model == .power || model == .exponential
        if usesLogOfX, points.contains(where: { $0.x <= 0 }) { throw .needsPositiveX }
        if usesLogOfY, points.contains(where: { $0.y <= 0 }) { throw .needsPositiveY }

        var degree = 1
        if case .polynomial(let chosen) = model { degree = chosen }
        guard (1...Self.maximumDegree).contains(degree) else { throw .notComputable }
        let x = usesLogOfX ? points.map { log($0.x) } : points.map(\.x)
        let y = usesLogOfY ? points.map { log($0.y) } : points.map(\.y)
        guard Set(x).count > degree else { throw .tooFewPoints(needed: degree + 1) }

        line = CenteredPolynomial(x: x, y: y, degree: degree)
        var coefficients = line.expanded()
        if usesLogOfY { coefficients[0] = exp(coefficients[0]) }
        guard coefficients.allSatisfy(\.isFinite), line.residual.isFinite, line.total.isFinite else { throw .notComputable }
        self.model = model
        self.coefficients = coefficients
        rSquared = line.total > 0 ? 1 - line.residual / line.total : nil
        pointCount = points.count
    }

    /// O Y da curva. Usa a forma centrada, que não perde casas como a equação aberta perde com X grande (anos, por exemplo).
    public func value(at x: Double) -> Double {
        switch model {
        case .polynomial: line.value(at: x)
        case .exponential: exp(line.value(at: x))
        case .power: exp(line.value(at: log(x)))
        case .logarithmic: line.value(at: log(x))
        }
    }
}

/// Polinômio ajustado com X trazido para perto de −1 a 1. Ajustar direto em x, x², x³… mistura números de tamanhos muito diferentes e
/// estraga as casas decimais.
private struct CenteredPolynomial: Hashable {
    private let center: Double
    private let scale: Double
    /// Coeficientes na variável centrada.
    private let terms: [Double]
    /// Soma dos quadrados do que sobrou e da variação total de Y.
    let residual: Double
    let total: Double

    /// Polinômios ortogonais (Forsythe): cada grau é ajustado sobre o que sobrou do anterior, sem resolver sistema.
    init(x: [Double], y: [Double], degree: Int) {
        let count = Double(x.count)
        let center = compensatedSum(x) / count
        let scale = x.reduce(0) { max($0, abs($1 - center)) }
        let t = x.map { ($0 - center) / scale }

        var terms = Array(repeating: 0.0, count: degree + 1)
        var remaining = y
        var total = 0.0
        // O polinômio do grau atual e o do anterior: valores em cada ponto e coeficientes.
        var values = Array(repeating: 1.0, count: x.count)
        var previousValues = Array(repeating: 0.0, count: x.count)
        var polynomial = [1.0]
        var previousPolynomial: [Double] = []
        var norm = count
        var previousNorm = count

        for order in 0...degree {
            // Duas passadas: a segunda recolhe o que a primeira perdeu no arredondamento.
            for _ in 0..<2 {
                let share = compensatedSum(zip(remaining, values).map { $0 * $1 }) / norm
                for (power, coefficient) in polynomial.enumerated() { terms[power] += share * coefficient }
                for index in remaining.indices { remaining[index] -= share * values[index] }
            }
            if order == 0 { total = compensatedSum(remaining.map { $0 * $0 }) }
            guard order < degree else { break }

            let shift = compensatedSum(zip(t, values).map { $0 * $1 * $1 }) / norm
            let ratio = order == 0 ? 0 : norm / previousNorm
            let nextValues = t.indices.map { (t[$0] - shift) * values[$0] - ratio * previousValues[$0] }
            var next = [0.0] + polynomial
            for (power, coefficient) in polynomial.enumerated() { next[power] -= shift * coefficient }
            for (power, coefficient) in previousPolynomial.enumerated() { next[power] -= ratio * coefficient }
            (previousValues, values) = (values, nextValues)
            (previousPolynomial, polynomial) = (polynomial, next)
            (previousNorm, norm) = (norm, compensatedSum(nextValues.map { $0 * $0 }))
        }

        self.center = center
        self.scale = scale
        self.terms = terms
        self.total = total
        residual = compensatedSum(remaining.map { $0 * $0 })
    }

    func value(at x: Double) -> Double {
        let t = (x - center) / scale
        return terms.reversed().reduce(0) { $0 * t + $1 }
    }

    /// Os coeficientes em X, para mostrar a equação.
    func expanded() -> [Double] {
        var result: [Double] = []
        for term in terms.reversed() {
            // result = result · (x − centro) / escala + termo
            var next = Array(repeating: 0.0, count: result.count + 1)
            for (power, coefficient) in result.enumerated() {
                next[power + 1] += coefficient / scale
                next[power] -= coefficient * center / scale
            }
            next[0] += term
            result = next
        }
        return result
    }
}
