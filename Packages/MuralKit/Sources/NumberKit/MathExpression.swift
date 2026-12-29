import Foundation

/// Uma conta digitada pela pessoa, como `a*sin(b*x)/x`, pronta para repetir com outros valores.
///
/// O mural pode vir de outra pessoa: só existem as operações daqui, com tamanho e profundidade limitados, e nada é executado como código.
/// Vírgula e ponto são decimais; `;` separa os valores de uma função. Ângulos em radianos.
public struct MathExpression: Hashable, Sendable {
    public static let maximumBytes = 1_000

    public enum Failure: Error, Hashable, Sendable {
        case empty
        case tooLong
        case tooDeep
        /// Acabou antes da hora: falta um valor ou fechar um parêntese.
        case incomplete
        case unexpected(String)
        /// Um literal positivo menor que o menor `Double` representável (`1e-400`), que viraria 0 em silêncio.
        case numberTooSmall(String)
        /// Um nome desconhecido antes de `(`. Não vira multiplicação: um erro de digitação daria uma conta errada sem aviso.
        case unknownFunction(String)
        /// `sin x`, sem os parênteses.
        case missingParentheses(function: String)
        case argumentCount(function: String, expected: Int)
    }

    public let source: String
    /// Os nomes que não são função nem constante, na ordem em que aparecem.
    public let variables: [String]
    /// A conta em ordem de execução (os valores antes da operação), para repetir milhares de vezes sem percorrer o texto.
    private let steps: [Step]

    public init(_ source: String) throws(Failure) {
        guard source.utf8.count <= Self.maximumBytes else { throw .tooLong }
        var parser = Parser(source)
        try parser.parse()
        self.source = source
        variables = parser.variables
        steps = parser.steps
    }

    /// Os números que muita gente lê de outro jeito, e o valor deles aqui: `1.000` é 1, e não mil.
    public var ambiguousNumbers: [(text: String, value: Double)] {
        source.matches(of: /[0-9]+[.,][0-9]{3}/).compactMap { match in
            let (before, after) = (source[..<match.startIndex].last, source[match.endIndex...].first)
            let continues = { (character: Character?) in character.map { $0.isNumber || $0 == "." || $0 == "," } == true }
            // `0,125` só se lê de um jeito.
            guard !continues(before), !continues(after), match.output.first != "0" else { return nil }
            return Double(match.output.replacing(",", with: ".")).map { (String(match.output), $0) }
        }
    }

    /// `values` segue a ordem de `variables`. Fora do domínio (raiz de negativo, divisão por zero) o resultado não é finito.
    public func evaluate(_ values: [Double]) -> Double {
        guard values.count == variables.count else { return .nan }
        return withUnsafeTemporaryAllocation(of: Double.self, capacity: steps.count) { stack in
            var top = -1
            for step in steps {
                switch step {
                case .number(let number):
                    top += 1
                    stack.initializeElement(at: top, to: number)
                case .variable(let index):
                    top += 1
                    stack.initializeElement(at: top, to: values[index])
                case .negate:
                    guard stack[top].isFinite else { return .nan }
                    stack[top] = -stack[top]
                case .function(let function):
                    // Não continua depois de um infinito ou indefinido: `atan(1/0)` e `1/ln(0)` não podem virar número comum.
                    guard stack[top].isFinite else { return .nan }
                    stack[top] = function.apply(stack[top])
                case .binary(let operation):
                    top -= 1
                    guard stack[top].isFinite && stack[top + 1].isFinite else { return .nan }
                    stack[top] = operation.apply(stack[top], stack[top + 1])
                }
            }
            return stack[0]
        }
    }
}

private enum Step: Hashable {
    case number(Double)
    case variable(Int)
    case negate
    case function(Function)
    case binary(Binary)
}

private enum Binary {
    case add, subtract, multiply, divide, power
    case min, max

    func apply(_ a: Double, _ b: Double) -> Double {
        switch self {
        case .add: a + b
        case .subtract: a - b
        case .multiply: a * b
        case .divide: a / b
        case .power: pow(a, b)
        // As do Swift devolvem um dos dois quando o outro não é número; aqui o erro tem de aparecer.
        case .min: a.isNaN || b.isNaN ? .nan : Swift.min(a, b)
        case .max: a.isNaN || b.isNaN ? .nan : Swift.max(a, b)
        }
    }
}

private enum Function: String {
    case sin, cos, tan, asin, acos, atan, sinh, cosh, tanh, exp, ln, log, sqrt, abs, round, floor, ceil

    /// Como se escreve em português e espanhol.
    static let aliases: [String: Function] = [
        "sen": .sin, "tg": .tan, "senh": .sinh, "tgh": .tanh, "raiz": .sqrt,
        "arcsen": .asin, "arcsin": .asin, "arccos": .acos, "arctan": .atan, "arctg": .atan,
    ]

    func apply(_ x: Double) -> Double {
        switch self {
        case .sin: Foundation.sin(x)
        case .cos: Foundation.cos(x)
        case .tan: Foundation.tan(x)
        case .asin: Foundation.asin(x)
        case .acos: Foundation.acos(x)
        case .atan: Foundation.atan(x)
        case .sinh: Foundation.sinh(x)
        case .cosh: Foundation.cosh(x)
        case .tanh: Foundation.tanh(x)
        case .exp: Foundation.exp(x)
        case .ln: Foundation.log(x)
        // Base 10, como no Excel e nas calculadoras.
        case .log: Foundation.log10(x)
        case .sqrt: x.squareRoot()
        case .abs: Swift.abs(x)
        case .round: x.rounded()
        case .floor: x.rounded(.down)
        case .ceil: x.rounded(.up)
        }
    }
}

private struct Parser {
    /// Uma linha secundária tem 512 KB de pilha; na compilação de desenvolvimento, 32 níveis de `sin(` gastam perto de 200 KB.
    private static let maximumDepth = 32

    private let text: [Character]
    private var index = 0
    private var depth = 0
    private(set) var steps: [Step] = []
    private(set) var variables: [String] = []

    init(_ source: String) {
        text = Array(source)
    }

    mutating func parse() throws(MathExpression.Failure) {
        guard next() != nil else { throw .empty }
        try sum()
        if let extra = next() { throw .unexpected(String(extra)) }
    }

    private mutating func sum() throws(MathExpression.Failure) {
        try product()
        while let operation = operation(["+": .add, "-": .subtract, "−": .subtract]) {
            try product()
            steps.append(.binary(operation))
        }
    }

    /// Da esquerda para a direita, também sem o sinal: `1/2x` é `(1/2)*x`.
    private mutating func product() throws(MathExpression.Failure) {
        try signed()
        while true {
            if let operation = operation(["*": .multiply, "×": .multiply, "·": .multiply, "/": .divide, "÷": .divide]) {
                try signed()
                steps.append(.binary(operation))
            } else if let character = next(), character == "(" || character == "π" || isNameStart(character) {
                // `2x` e `2(x+1)`. Um número não entra aqui: `1 000` viraria 1 × 0. Por `signed`, que conta a profundidade.
                try signed()
                steps.append(.binary(.multiply))
            } else {
                return
            }
        }
    }

    /// O sinal vale para a potência inteira: `-x^2` é `-(x^2)`. Toda repetição aninhada passa por aqui, onde a profundidade é contada.
    private mutating func signed() throws(MathExpression.Failure) {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maximumDepth else { throw .tooDeep }
        switch next() {
        case "+":
            index += 1
            try signed()
        case "-", "−":
            index += 1
            try signed()
            steps.append(.negate)
        default:
            try power()
        }
    }

    /// Da direita para a esquerda: `2^3^2` é `2^9`.
    private mutating func power() throws(MathExpression.Failure) {
        try atom()
        guard next() == "^" else { return }
        index += 1
        try signed()
        steps.append(.binary(.power))
    }

    private mutating func atom() throws(MathExpression.Failure) {
        guard let character = next() else { throw .incomplete }
        if character == "(" {
            index += 1
            try sum()
            try close()
        } else if isDigit(at: index) || (character == "." && isDigit(at: index + 1)) {
            try number()
        } else if character == "π" {
            index += 1
            steps.append(.number(.pi))
        } else if isNameStart(character) {
            try name()
        } else {
            throw .unexpected(String(character))
        }
    }

    private mutating func number() throws(MathExpression.Failure) {
        var digits = takeDigits()
        if index < text.count, text[index] == "." || text[index] == ",", isDigit(at: index + 1) {
            index += 1
            digits += "." + takeDigits()
        }
        // `2e3` é 2000; `2e` e `2e-x` usam a constante `e`.
        if index < text.count, text[index] == "e" || text[index] == "E" {
            let hasSign = index + 1 < text.count && (text[index + 1] == "-" || text[index + 1] == "+")
            if isDigit(at: index + (hasSign ? 2 : 1)) {
                digits += hasSign ? "e\(text[index + 1])" : "e"
                index += hasSign ? 2 : 1
                digits += takeDigits()
            }
        }
        let normalized = digits.first == "." ? "0" + digits : digits
        guard let value = Double(normalized), value.isFinite else { throw .unexpected(digits) }
        // Literal não nulo que zerou por ficar abaixo do menor número representável (`1e-400`).
        let mantissa = normalized.prefix { $0 != "e" && $0 != "E" }
        if value == 0, mantissa.contains(where: { ("1"..."9").contains($0) }) { throw .numberTooSmall(digits) }
        steps.append(.number(value))
    }

    private mutating func name() throws(MathExpression.Failure) {
        let start = index
        while index < text.count, isNameStart(text[index]) || isDigit(at: index) { index += 1 }
        let name = String(text[start..<index])
        let key = name.lowercased()

        if let function = Function(rawValue: key) ?? Function.aliases[key] {
            try arguments(of: name, count: 1)
            steps.append(.function(function))
        } else if key == "min" || key == "max" {
            try arguments(of: name, count: 2)
            steps.append(.binary(key == "min" ? .min : .max))
        } else if key == "pi" {
            steps.append(.number(.pi))
        } else if name == "e" {
            steps.append(.number(M_E))
        } else if next() == "(" {
            throw .unknownFunction(name)
        } else {
            let position = variables.firstIndex(of: name) ?? variables.count
            if position == variables.count { variables.append(name) }
            steps.append(.variable(position))
        }
    }

    private mutating func arguments(of function: String, count: Int) throws(MathExpression.Failure) {
        guard next() == "(" else { throw .missingParentheses(function: function) }
        index += 1
        try sum()
        var found = 1
        while next() == ";" {
            index += 1
            try sum()
            found += 1
        }
        try close()
        guard found == count else { throw .argumentCount(function: function, expected: count) }
    }

    private mutating func close() throws(MathExpression.Failure) {
        guard let character = next() else { throw .incomplete }
        guard character == ")" else { throw .unexpected(String(character)) }
        index += 1
    }

    /// O próximo caractere que não é espaço, sem passar dele.
    private mutating func next() -> Character? {
        while index < text.count, text[index].isWhitespace { index += 1 }
        return index < text.count ? text[index] : nil
    }

    private mutating func operation(_ options: [Character: Binary]) -> Binary? {
        guard let character = next(), let operation = options[character] else { return nil }
        index += 1
        return operation
    }

    private mutating func takeDigits() -> String {
        let start = index
        while isDigit(at: index) { index += 1 }
        return String(text[start..<index])
    }

    /// Só de 0 a 9: `isNumber` aceitaria `²` e algarismos de outras escritas, que `Double` recusa.
    private func isDigit(at position: Int) -> Bool {
        position < text.count && ("0"..."9").contains(text[position]) && text[position].isASCII
    }

    /// `π` fica de fora: `2πr` é 2 × π × r, e não um nome `πr`.
    private func isNameStart(_ character: Character) -> Bool {
        (character.isLetter && character != "π") || character == "_"
    }
}
