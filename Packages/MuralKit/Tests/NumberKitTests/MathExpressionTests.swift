import Foundation
import NumberKit
import Testing

@Suite("Contas digitadas")
struct MathExpressionTests {
    private func value(_ source: String, _ values: [Double] = []) throws -> Double {
        try MathExpression(source).evaluate(values)
    }

    private func failure(_ source: String) -> MathExpression.Failure? {
        do {
            _ = try MathExpression(source)
            return nil
        } catch {
            return error
        }
    }

    @Test(
        "Ordem das operações",
        arguments: [
            ("1+2*3", 7), ("(1+2)*3", 9), ("10-4-3", 3), ("100/10/2", 5), ("2^3^2", 512), ("-3^2", -9), ("(-3)^2", 9), ("2^-1", 0.5),
            ("2*-3", -6), ("--4", 4), ("+5−2", 3), ("6÷2×5", 15), ("7·2", 14), ("2 ^ 2 * 3", 12),
        ])
    func precedence(source: String, expected: Double) throws {
        #expect(try value(source) == expected)
    }

    @Test(
        "Números com vírgula, ponto e potência de dez",
        arguments: [("9,81", 9.81), ("9.81", 9.81), (".5", 0.5), ("1,5e-3", 0.0015), ("2E3", 2_000), ("1e+2", 100)])
    func numbers(source: String, expected: Double) throws {
        #expect(try value(source) == expected)
    }

    @Test("Multiplicação sem o sinal, como se escreve à mão")
    func impliedProduct() throws {
        #expect(try value("2x", [5]) == 10)
        #expect(try value("2x^2", [5]) == 50)
        #expect(try value("3(x+1)(x-1)", [5]) == 72)
        #expect(try value("2pi") == 2 * Double.pi)
        #expect(try value("2πr", [3]) == 6 * Double.pi)
        #expect(try value("rπ", [3]) == 3 * Double.pi)
        #expect(try value("2e") == 2 * M_E)
        #expect(try value("2e-x", [1]) == 2 * M_E - 1)
        #expect(try value("1/2x", [4]) == 2)
        #expect(try value("a sen(b x)/x", [3, 2, 4]) == 3 * sin(8.0) / 4)
    }

    @Test(
        "Funções, também em português",
        arguments: [
            ("sin(1)", 0.8414709848078965), ("SEN(1)", 0.8414709848078965), ("tg(1)", 1.5574077246549023), ("raiz(16)", 4), ("sqrt(16)", 4),
            ("ln(e)", 1), ("log(1000)", 3),
            ("exp(0)", 1), ("abs(-2,5)", 2.5), ("max(2,5;3)", 3), ("min(2,5; 3)", 2.5), ("arctan(1)*4", Double.pi), ("π", Double.pi),
        ])
    func functions(source: String, expected: Double) throws {
        #expect(abs(try value(source) - expected) < 1e-12)
    }

    @Test("Os nomes livres saem na ordem em que aparecem, sem repetir e distinguindo maiúsculas")
    func variables() throws {
        #expect(try MathExpression("a*sin(b*x)/x + A").variables == ["a", "b", "x", "A"])
        #expect(try MathExpression("Tensão * corrente_1").variables == ["Tensão", "corrente_1"])
        #expect(try MathExpression("2*pi").variables.isEmpty)
    }

    @Test("Fora do domínio o resultado não é finito, e nunca zero")
    func outsideDomain() throws {
        #expect(try value("1/x", [0]) == .infinity)
        #expect(try value("raiz(x)", [-1]).isNaN)
        #expect(try value("ln(x)", [-1]).isNaN)
        #expect(try value("max(raiz(x);1)", [-1]).isNaN)
        #expect(try value("x", []).isNaN)
        // Uma operação inválida interna não pode ser escondida pela operação seguinte (A2).
        for invalid in ["1/(1/0)", "min(1/0;2)", "max(1/0;2)", "atan(1/0)", "1/ln(0)", "(sqrt(-1))^0", "1^sqrt(-1)"] {
            let result = try value(invalid)
            #expect(!result.isFinite, "\(invalid) virou \(result)")
        }
        #expect(try !value("1/(1/x)", [0]).isFinite)
        #expect(try value("1/(1/x)", [2]) == 2)
    }

    @Test("Cada erro de digitação tem o seu motivo; nenhum vira conta errada")
    func failures() {
        #expect(failure("  ") == .empty)
        #expect(failure("2+") == .incomplete)
        #expect(failure("(1+2") == .incomplete)
        #expect(failure("2+*3") == .unexpected("*"))
        #expect(failure("(1+2))") == .unexpected(")"))
        #expect(failure("()") == .unexpected(")"))
        #expect(failure("1 000") == .unexpected("0"))
        #expect(failure("1.000,5") == .unexpected(","))
        #expect(failure("x²") == .unexpected("²"))
        #expect(failure("1e999") == .unexpected("1e999"))
        #expect(failure("1e-400") == .numberTooSmall("1e-400"))
        #expect(failure("0.001e-325") == .numberTooSmall("0.001e-325"))
        #expect(failure("0e-400") == nil)
        #expect(failure("5e-324") == nil)
        #expect(failure("sen x") == .missingParentheses(function: "sen"))
        #expect(failure("snh(x)") == .unknownFunction("snh"))
        #expect(failure("max(1,5)") == .argumentCount(function: "max", expected: 2))
        #expect(failure("sin(1;2)") == .argumentCount(function: "sin", expected: 1))
    }

    @Test("Texto enorme ou aninhado demais é recusado sem travar")
    func hostileInput() {
        #expect(failure(String(repeating: "1+", count: 1_000_000)) == .tooLong)
        for opening in ["(", "-", "2^", "sin(", "2("] {
            let count = MathExpression.maximumBytes / opening.utf8.count - 1
            #expect(failure(String(repeating: opening, count: count) + "1") == .tooDeep)
        }
        #expect(failure("a" + String(repeating: "\u{301}", count: 400)) == nil)
    }

    @Test("Vinte mil contas sorteadas: aceita ou recusa, sem derrubar o app")
    func randomInput() {
        let pieces = [
            "1", "2,5", ".", ",", ";", "(", ")", "+", "-", "*", "/", "^", "x", "a", "sin", "max", "(", ")", "e", "pi", " ", "²", "é", "1e",
            "\u{0}",
        ]
        var generator = SplitMix(state: 27)
        var accepted = 0
        for _ in 0..<20_000 {
            let source = (0..<Int.random(in: 1...12, using: &generator)).map { _ in pieces.randomElement(using: &generator)! }.joined()
            guard let expression = try? MathExpression(source) else { continue }
            _ = expression.evaluate(expression.variables.map { _ in 1.5 })
            accepted += 1
        }
        #expect(accepted > 500)
    }

    @Test("Avisa como leu um número que parece milhar")
    func ambiguousNumbers() throws {
        let found = try MathExpression("1.000*x + 25,500 + 0,125 + 1,5 + 3.1415").ambiguousNumbers
        #expect(found.map(\.text) == ["1.000", "25,500"] && found.map(\.value) == [1, 25.5])
        #expect(try MathExpression("1.000*x").evaluate([2]) == 2)
    }
}

/// Sorteio que se repete: uma falha aparece de novo na próxima vez.
private struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
