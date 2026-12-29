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
        /// Grau fora do limite, ou pontos tão espalhados que a equação mostrada não daria os valores da curva.
        case notComputable
    }

    /// O grau vem gravado no mural, que pode ser de outra pessoa.
    public static let maximumDegree = 5

    public let model: Model
    /// Na ordem da equação: `c0 + c1·x + c2·x²…` no polinômio; `a` e `b` nos outros. Onde se lê `x`, vale `x − offset`.
    public let coefficients: [Double]
    /// Quase sempre 0. Com X longe do zero (anos, por exemplo) é o menor X: `3·e^(0,5·(x − 2015))`. Sem isso, `a` seria tão pequeno que
    /// viraria 0, e os termos do polinômio seriam bilhões que se cancelam.
    public let offset: Double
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
        // A reta fica na forma de sempre; em escala logarítmica de X, o deslocamento não faria sentido.
        let needsOffset = !usesLogOfX && (degree > 1 || model == .exponential) && abs(line.center) > 10 * line.scale
        let offset = needsOffset ? x.min() ?? 0 : 0
        var coefficients = line.expanded(around: offset)
        for x in x {
            let equation = coefficients.reversed().reduce(0) { $0 * (x - offset) + $1 }
            // Ao contrário, para recusar também o que não é número.
            guard abs(equation - line.value(at: x)) <= 1e-6 * line.spread else { throw .notComputable }
        }
        if usesLogOfY {
            coefficients[0] = exp(coefficients[0])
            guard coefficients[0].isNormal else { throw .notComputable }
        }
        self.model = model
        self.offset = offset
        self.coefficients = coefficients
        rSquared = line.rSquared
        pointCount = points.count
        // Confere a equação depois de imprimir os números (incluindo o deslocamento), para nunca exibir uma fórmula que diverja da curva.
        guard printableForm() != nil else { throw .notComputable }
    }

    /// O Y da curva, pela mesma forma que deu o R².
    public func value(at x: Double) -> Double {
        switch model {
        case .polynomial: line.value(at: x)
        case .exponential: exp(line.value(at: x))
        case .power: exp(line.value(at: log(x)))
        case .logarithmic: line.value(at: log(x))
        }
    }
}

// MARK: Texto

extension Trend {
    /// Se a curva passa por todos os pontos só por falta deles: o R² dá 1 e não diz nada.
    public var isExact: Bool {
        if case .polynomial(let degree) = model { return pointCount <= degree + 1 }
        return pointCount <= 2
    }

    /// `y = 2,5·x² − 3·x + 1`, com quantas casas a conta pedir (no mínimo 6 algarismos) para quem a copiar chegar à curva desenhada.
    public func equation(locale: Locale = .autoupdatingCurrent) -> String {
        let form = printableForm() ?? (coefficients: coefficients, coeffDigits: 17, offsetDigits: 17)
        return "y = " + text(form.coefficients, coeffDigits: form.coeffDigits, offsetDigits: form.offsetDigits, locale: locale)
    }

    /// Sem os termos que não mudam a curva: a parábola ajustada a uma reta traria um `8×10⁻¹⁸·x²`, que é só sobra de arredondamento.
    private var withoutNoise: [Double] {
        guard case .polynomial = model else { return coefficients }
        let reach = abs(line.center - offset) + line.scale
        let sizes = coefficients.enumerated().map { abs($1) * pow(reach, Double($0)) }
        let largest = sizes.max() ?? 0
        return zip(coefficients, sizes).map { $1 <= largest * 1e-12 ? 0 : $0 }
    }

    /// Encontra a menor quantidade de algarismos (de 6 até 17, tanto nos coeficientes quanto no deslocamento) cuja forma **impressa**
    /// reproduz a curva desenhada dentro da tolerância. `nil` se nem 17 algarismos conseguirem representar a curva com fidelidade.
    private func printableForm() -> (coefficients: [Double], coeffDigits: Int, offsetDigits: Int)? {
        let offsetCandidates: [Int]
        if offset == 0 {
            offsetCandidates = [6]
        } else {
            let minimum =
                (6...17).first { digits in
                    let printed = offset.printedValue(digits: digits)
                    return abs(printed - offset) <= line.scale * 1e-6
                } ?? 17
            offsetCandidates = minimum == 17 ? [17] : [minimum, 17]
        }
        for offsetDigits in offsetCandidates {
            let printedOffset = offset.printedValue(digits: offsetDigits)
            for exact in [withoutNoise, coefficients] {
                for coeffDigits in 6...17 {
                    let printed = exact.map { $0.printedValue(digits: coeffDigits) }
                    if matchesCurve(printed, offset: printedOffset) {
                        return (printed, coeffDigits, offsetDigits)
                    }
                }
            }
        }
        return nil
    }

    private func matchesCurve(_ coefficients: [Double], offset: Double) -> Bool {
        (-10...10).allSatisfy { step in
            let position = line.center + line.scale * Double(step) / 10
            let x = model == .power || model == .logarithmic ? exp(position) : position
            let (t, expected) = (x - offset, value(at: x))
            let (result, tolerance) =
                switch model {
                case .polynomial: (coefficients.reversed().reduce(0) { $0 * t + $1 }, line.spread * 1e-3)
                case .logarithmic: (coefficients[0] + coefficients[1] * log(x), line.spread * 1e-3)
                case .exponential: (coefficients[0] * exp(coefficients[1] * t), abs(expected) * 1e-3)
                case .power: (coefficients[0] * pow(x, coefficients[1]), abs(expected) * 1e-3)
                }
            return result.isFinite && abs(result - expected) <= max(tolerance, abs(expected) * 1e-6)
        }
    }

    private func text(_ coefficients: [Double], coeffDigits: Int, offsetDigits: Int, locale: Locale) -> String {
        let shift = abs(offset).equationText(digits: offsetDigits, locale: locale)
        let x = offset == 0 ? "x" : "(x \(offset < 0 ? "+" : "−") \(shift))"
        let (a, b) = (coefficients[0], coefficients[1])
        let factor = "\(b < 0 ? "−" : "")\(abs(b).equationText(digits: coeffDigits, locale: locale))"
        switch model {
        case .polynomial, .logarithmic:
            var result = ""
            // Do maior grau para o menor; no logaritmo, a constante vem antes.
            let terms = Array(coefficients.enumerated())
            for (power, coefficient) in model == .logarithmic ? terms : terms.reversed() where coefficient != 0 {
                let variable = model == .logarithmic ? "ln(x)" : power == 1 ? x : x + power.superscript
                let size = abs(coefficient)
                result += result.isEmpty ? (coefficient < 0 ? "−" : "") : (coefficient < 0 ? " − " : " + ")
                let number = size.equationText(digits: coeffDigits, locale: locale)
                result += power == 0 ? number : size == 1 ? variable : number + "·" + variable
            }
            return result.isEmpty ? "0" : result
        case .exponential: return "\(a.equationText(digits: coeffDigits, locale: locale))·e^(\(factor)·\(x))"
        case .power: return "\(a.equationText(digits: coeffDigits, locale: locale))·x^(\(factor))"
        }
    }
}

extension Double {
    /// O valor exato que quem ler o número impresso com `digits` algarismos significativos vai obter de volta.
    fileprivate func printedValue(digits: Int) -> Double {
        guard self != 0, isFinite else { return self }
        return Double(String(format: "%.\(digits - 1)e", self)) ?? self
    }

    /// Só para números que já não são negativos. Preserva até 17 algarismos sem truncar no formatador do sistema; os muito grandes e os
    /// muito pequenos saem como `1,5×10⁻⁷`.
    fileprivate func equationText(digits: Int, locale: Locale) -> String {
        guard self != 0 else { return "0" }
        let formatted = String(format: "%.\(digits - 1)e", self)
        let parsed = Double(formatted) ?? self
        let parts = formatted.split(separator: "e")
        guard parts.count == 2, let power = Int(parts[1]) else {
            let style = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...digits)).grouping(.never).locale(locale)
            return parsed.formatted(style)
        }
        let decimal = locale.decimalSeparator ?? "."
        if parsed >= 1e-4 && parsed < 1e9 {
            return Self.plainDecimal(mantissa: String(parts[0]), exponent: power, decimalSeparator: decimal)
        }
        let mantissa = Self.trimmedMantissa(String(parts[0]), decimalSeparator: decimal)
        return "\(mantissa)×10\(power.superscript)"
    }

    private static func trimmedMantissa(_ raw: String, decimalSeparator: String) -> String {
        var text = raw
        if text.contains(".") {
            while text.last == "0" { text.removeLast() }
            if text.last == "." { text.removeLast() }
        }
        return decimalSeparator == "." ? text : text.replacing(".", with: decimalSeparator)
    }

    private static func plainDecimal(mantissa: String, exponent: Int, decimalSeparator: String) -> String {
        let digits = mantissa.filter { $0 != "." }
        let point = 1 + exponent
        let raw: String
        if point <= 0 {
            raw = "0." + String(repeating: "0", count: -point) + digits
        } else if point >= digits.count {
            raw = digits + String(repeating: "0", count: point - digits.count)
        } else {
            let split = digits.index(digits.startIndex, offsetBy: point)
            raw = String(digits[..<split]) + "." + String(digits[split...])
        }
        return trimmedMantissa(raw, decimalSeparator: decimalSeparator)
    }
}

extension Int {
    fileprivate var superscript: String {
        String(String(self).map { $0 == "-" ? "⁻" : Array("⁰¹²³⁴⁵⁶⁷⁸⁹")[$0.wholeNumberValue ?? 0] })
    }
}

/// Polinômio ajustado com X trazido para perto de −1 a 1 e somando polinômios ortogonais (Forsythe): cada grau é ajustado sobre o que
/// sobrou do anterior. Ajustar direto em x, x², x³… mistura números de tamanhos muito diferentes e estraga as casas decimais.
private struct CenteredPolynomial: Hashable {
    let center: Double
    let scale: Double
    /// A maior distância de um Y até a média.
    let spread: Double
    let rSquared: Double?
    /// O quanto entra de cada polinômio, e a receita de cada um: `p(k+1) = (t − shift)·p(k) − ratio·p(k−1)`.
    private let shares: [Double]
    private let shifts: [Double]
    private let ratios: [Double]

    init(x: [Double], y: [Double], degree: Int) {
        let count = Double(x.count)
        let center = compensatedSum(x) / count
        let scale = x.reduce(0) { max($0, abs($1 - center)) }
        let t = x.map { ($0 - center) / scale }

        var shares: [Double] = []
        var shifts: [Double] = []
        var ratios: [Double] = []
        // Todos os Y iguais: sobra zero exato, e não o arredondamento da média, que daria um R² sem sentido.
        let level = y.allSatisfy { $0 == y[0] } ? y[0] : 0
        var remaining = y.map { $0 - level }
        var deviations: [Double] = []
        var values = Array(repeating: 1.0, count: x.count)
        var previousValues = Array(repeating: 0.0, count: x.count)
        var norm = count
        var previousNorm = count

        for order in 0...degree {
            let share = compensatedSum(zip(remaining, values).map { $0 * $1 }) / norm
            shares.append(share)
            for index in remaining.indices { remaining[index] -= share * values[index] }
            if order == 0 { deviations = remaining }
            guard order < degree else { break }

            let shift = compensatedSum(zip(t, values).map { $0 * $1 * $1 }) / norm
            let ratio = order == 0 ? 0 : norm / previousNorm
            let nextValues = t.indices.map { (t[$0] - shift) * values[$0] - ratio * previousValues[$0] }
            shifts.append(shift)
            ratios.append(ratio)
            (previousValues, values) = (values, nextValues)
            (previousNorm, norm) = (norm, compensatedSum(nextValues.map { $0 * $0 }))
        }

        // Em relação à maior distância: ao quadrado, números minúsculos virariam 0 e enormes estourariam.
        let spread = deviations.reduce(0) { max($0, abs($1)) }
        let squares = { (numbers: [Double]) in compensatedSum(numbers.map { ($0 / spread) * ($0 / spread) }) }
        self.center = center
        self.scale = scale
        self.spread = spread
        shares[0] += level
        self.shares = shares
        self.shifts = shifts
        self.ratios = ratios
        rSquared = spread > 0 ? max(0, 1 - squares(remaining) / squares(deviations)) : nil
    }

    func value(at x: Double) -> Double {
        let t = (x - center) / scale
        var (previous, current) = (0.0, 1.0)
        var sum = shares[0]
        for index in shifts.indices {
            (previous, current) = (current, (t - shifts[index]) * current - ratios[index] * previous)
            sum += shares[index + 1] * current
        }
        return sum
    }

    /// Os coeficientes em `x − offset`, para mostrar a equação.
    func expanded(around offset: Double) -> [Double] {
        let start = (offset - center) / scale
        var previous: [Double] = []
        var current = [1.0]
        var result = [shares[0]] + Array(repeating: 0, count: shifts.count)
        for index in shifts.indices {
            // t − shift = (x − offset) / escala + (início − shift)
            var next = Array(repeating: 0.0, count: current.count + 1)
            for (power, coefficient) in current.enumerated() {
                next[power + 1] += coefficient / scale
                next[power] += (start - shifts[index]) * coefficient
            }
            for (power, coefficient) in previous.enumerated() { next[power] -= ratios[index] * coefficient }
            for (power, coefficient) in next.enumerated() { result[power] += shares[index + 1] * coefficient }
            (previous, current) = (current, next)
        }
        return result
    }
}
