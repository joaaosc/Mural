import Foundation
import Testing

@testable import MuralKit

@Suite("Fórmulas LaTeX em notas")
struct LaTeXMathTests {
    @Test("Valores em dinheiro nunca viram fórmula")
    func currencyIsNeverMath() {
        let samples = [
            "R$ 5 e R$ 10",
            "Custou R$5 e depois R$10.",
            "Entre US$ 10,00 e US$ 25,00",
            "Between $5 and $10",
            "Faixa $5-$10 ou $50/$100",
            "Custou $5 (BRL) e outro $10",
            "Apenas $50 na conta",
            "Custa \\$5 e \\$10",
            "Preço: $50\nOutro: $20",
        ]
        for sample in samples {
            let hasMath = LaTeXMath.containsMath(in: sample)
            #expect(hasMath == false, "Não deveria reconhecer fórmula em: \(sample)")
            #expect(LaTeXMath.parse(sample) == [.text(sample)])
        }
    }

    @Test("Dinheiro antes de fórmula válida na mesma linha não estraga a fórmula")
    func currencyBeforeValidFormulaOnSameLine() {
        let text = "O livro custou $5 e tem $x = 2$."
        let segments = LaTeXMath.parse(text)
        #expect(
            segments == [
                .text("O livro custou $5 e tem "),
                .math(.init(latex: "x = 2", mode: .inline, raw: "$x = 2$")),
                .text("."),
            ])
    }

    @Test("Dinheiro na linha anterior não captura fórmula da linha seguinte")
    func currencyOnPreviousLineDoesNotCaptureNextLine() {
        let text = "Preço: $50\n($x = 1$)"
        let segments = LaTeXMath.parse(text)
        #expect(
            segments == [
                .text("Preço: $50\n("),
                .math(.init(latex: "x = 1", mode: .inline, raw: "$x = 1$")),
                .text(")"),
            ])
    }

    @Test("Fórmulas em linha e em bloco são separadas corretamente")
    func parsesInlineAndDisplayMath() {
        let text = "Ângulo $\\varphi$ até $128^\\circ$:\n$$RM(\\varphi) = \\Delta\\,g\\,GZ(\\varphi)$$"
        let segments = LaTeXMath.parse(text)
        #expect(
            segments == [
                .text("Ângulo "),
                .math(.init(latex: "\\varphi", mode: .inline, raw: "$\\varphi$")),
                .text(" até "),
                .math(.init(latex: "128^\\circ", mode: .inline, raw: "$128^\\circ$")),
                .text(":\n"),
                .math(
                    .init(
                        latex: "RM(\\varphi) = \\Delta\\,g\\,GZ(\\varphi)", mode: .display,
                        raw: "$$RM(\\varphi) = \\Delta\\,g\\,GZ(\\varphi)$$")),
            ])
    }

    @Test("Bloco display de várias linhas mantém a fórmula inteira")
    func parsesMultilineDisplayBlock() {
        let text = """
            $$
            GM = KB + \\frac{I_T}{\\nabla} - KG = 1.18\\,\\mathrm{m}
            $$
            """
        let segments = LaTeXMath.parse(text)
        #expect(
            segments == [
                .math(
                    .init(
                        latex: "GM = KB + \\frac{I_T}{\\nabla} - KG = 1.18\\,\\mathrm{m}",
                        mode: .display,
                        raw: text))
            ])
    }

    @Test("Código em linha e cercas de código não são interpretados como LaTeX")
    func codeSpansAndFencesStayLiteral() {
        let inlineCode = "Escreva `$x + y$` para obter $x + y$."
        #expect(
            LaTeXMath.parse(inlineCode) == [
                .text("Escreva `$x + y$` para obter "),
                .math(.init(latex: "x + y", mode: .inline, raw: "$x + y$")),
                .text("."),
            ])

        let fencedOnly = """
            ```bash
            echo $HOME $PATH
            ```
            """
        let hasMathInFence = LaTeXMath.containsMath(in: fencedOnly)
        #expect(hasMathInFence == false)
    }

    @Test("Escapes de cifrão dentro e fora da fórmula")
    func handlesEscapedDollarSigns() {
        let text = "Custa \\$5 e a função é $f(\\$1) = 2$."
        let segments = LaTeXMath.parse(text)
        #expect(
            segments == [
                .text("Custa \\$5 e a função é "),
                .math(.init(latex: "f(\\$1) = 2", mode: .inline, raw: "$f(\\$1) = 2$")),
                .text("."),
            ])
    }

    @Test("Descrição para VoiceOver traduz as quatro fórmulas do mural 16 sem comandos crus")
    func spokenDescriptionForMural16Formulas() {
        let gm = LaTeXMath.spokenDescription(for: #"GM = KB + \frac{I_T}{\nabla} - KG = 0.54 + 1.68 - 1.04 = 1.18\,\mathrm{m}"#)
        let cb = LaTeXMath.spokenDescription(
            for: #"C_B = \frac{\nabla}{L_{WL}\,B_{WL}\,T_C} = \frac{4.73}{9.60 \times 3.10 \times 0.42} = 0.38"#)
        let fn = LaTeXMath.spokenDescription(
            for: #"\mathit{Fn} = \frac{V}{\sqrt{g\,L_{WL}}} = \frac{3.86}{\sqrt{9.81 \times 9.60}} = 0.40"#)
        let rm = LaTeXMath.spokenDescription(for: #"RM(\varphi) = \Delta\,g\,GZ(\varphi)"#)
        let deg = LaTeXMath.spokenDescription(for: #"128^\circ"#)

        #expect(gm.contains("\\") == false)
        #expect(gm.contains("∇"))
        #expect(gm.contains("1.18 m"))

        #expect(cb.contains("\\") == false)
        #expect(cb.contains("×"))
        #expect(cb.contains("0.38"))

        #expect(fn.contains("\\") == false)
        #expect(fn.contains("√("))
        #expect(fn.contains("Fn"))

        #expect(rm.contains("\\") == false)
        #expect(rm.contains("φ"))
        #expect(rm.contains("Δ"))

        #expect(deg == "128°")
    }
}
