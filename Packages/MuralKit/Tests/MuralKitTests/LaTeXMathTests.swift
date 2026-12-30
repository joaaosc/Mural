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
            "export PATH=$HOME/bin:$PATH",
            "PATH=${HOME}/bin:${PATH}",
            "cp $dir/$file $1/$2",
            "$_A/$_B",
        ]
        for sample in samples {
            let hasMath = LaTeXMath.containsMath(in: sample)
            #expect(hasMath == false, "Não deveria reconhecer fórmula em: \(sample)")
            #expect(LaTeXMath.parse(sample) == [.text(sample)])
        }
    }

    @Test(
        "O sufixo colado na fórmula é da frase, e não impede que ela feche",
        arguments: ["o $n$th termo", "das $n$te Glied", "o $n$-ésimo termo", "o $n$ésimo termo", "os $n$s"])
    func suffixAfterFormula(_ text: String) {
        #expect(LaTeXMath.parse(text).contains(.math(.init(latex: "n", mode: .inline, raw: "$n$"))))
    }

    @Test(
        "O cifrão no endereço de um link é do endereço",
        arguments: [
            "[guia](https://example.org/$x$/a)",
            "[guia](https://example.org/$x$/a \"Guia\")",
            "[guia](https://example.org/f($x$)/a)",
            "<https://example.org/$x$/a>",
        ])
    func dollarInsideAddress(_ text: String) {
        #expect(LaTeXMath.parse(text) == [.text(text)])
        #expect(!LaTeXMath.containsMath(in: text))
        // Fora do endereço, a fórmula da mesma linha continua valendo.
        #expect(
            LaTeXMath.parse(text + " e $y$") == [
                .text(text + " e "), .math(.init(latex: "y", mode: .inline, raw: "$y$")),
            ])
    }

    @Test("O que só parece um link não esconde a fórmula", arguments: ["[a](ver $x$ abaixo)", "a<b $x$ c>d", "[a] ($x$)", "(a](($x$"])
    func notAnAddress(_ text: String) {
        #expect(LaTeXMath.parse(text).contains(.math(.init(latex: "x", mode: .inline, raw: "$x$"))))
    }

    @Test(
        "Texto hostil é lido na hora", .timeLimit(.minutes(1)),
        arguments: ["](", "](a ", "](a \"", "<", "<a:", "$", "$$", "$a", "`", "\\", "$ab$cdef"])
    func hostileText(_ piece: String) {
        let text = String(repeating: piece, count: 400_000 / piece.count) + " $x$"
        #expect(LaTeXMath.parse(text).last == .math(.init(latex: "x", mode: .inline, raw: "$x$")))
    }

    @Test("Negrito e link que atravessam uma fórmula continuam valendo, e a fórmula volta inteira")
    func markdownAroundFormulas() throws {
        let text = "**valor $a*b*c$ aqui** e [veja $x_1$ e $x_2$](https://example.org) por `$5`"
        let (result, formulas) = LaTeXMath.markdown(text)
        #expect(String(result.characters) == "valor $a*b*c$ aqui e veja $x_1$ e $x_2$ por $5")
        #expect(formulas.map(\.latex) == ["a*b*c", "x_1", "x_2"])
        let runs = result.runs.compactMap { run in run[LaTeXMath.FormulaIndex.self].map { ($0, run) } }
        #expect(runs.map(\.0) == [0, 1, 2])
        #expect(runs.first?.1.inlinePresentationIntent == .stronglyEmphasized && runs.first?.1.link == nil)
        #expect(runs.dropFirst().allSatisfy { $0.1.link?.absoluteString == "https://example.org" })
        #expect(runs.map { String(result[$0.1.range].characters) } == formulas.map(\.raw))
    }

    @Test("Fórmulas iguais e vizinhas, ícones de uso privado e fórmula na descrição de uma imagem não trocam uma pela outra")
    func markdownKeepsEachFormula() {
        let icon = "\u{F0000}\u{F0001}\u{100000}"
        let links = "[$x$](https://a.example)[$x$](https://b.example)"
        let (result, formulas) = LaTeXMath.markdown("\(icon)\(links)$y$ ![$z$](https://c.example/i.png)$w$")
        #expect(formulas.map(\.latex) == ["x", "x", "y", "z", "w"])
        #expect(result.runs[LaTeXMath.FormulaIndex.self].compactMap(\.0).filter { $0 != 3 } == [0, 1, 2, 4])
        #expect(String(result.characters).hasPrefix(icon + "$x$$x$$y$"))
        #expect(LaTeXMath.markdown("sem **fórmula**").formulas.isEmpty)
        #expect(String(LaTeXMath.markdown("sem **fórmula**").text.characters) == "sem fórmula")
    }

    @Test(
        "Fórmula de verdade, mesmo longa, não passa do limite de níveis",
        arguments: [
            #"GM = KB + \frac{I_T}{\nabla} - KG = 0.54 + 1.68 - 1.04 = 1.18\,\mathrm{m}"#,
            String(repeating: #"1+\frac{1}{"#, count: 15) + "x" + String(repeating: "}", count: 15),
            String(repeating: #"\frac{1}{2} + \sqrt[3]{x^2_1} \cdot "#, count: 90) + "1",
            #"\begin{pmatrix}"# + String(repeating: #"\mathrm{a}_{1} & \hat{b} & \sin\theta \\ "#, count: 80) + #"\end{pmatrix}"#,
            String(repeating: #"\left[0, 1\right[ \cup [2, 3[ \,"#, count: 90),
            String(repeating: #"\mathbf{A}\mathbf{B}\sin\theta\cos\phi "#, count: 12) + "= 0",
        ])
    func realFormulasAreNotTooNested(_ latex: String) {
        #expect(!LaTeXMath.isTooNested(latex))
    }

    @Test(
        "Fórmula com centenas de níveis é recusada, com chaves ou sem",
        arguments: [
            (#"\sqrt{"#, "1", "}"), (#"\sqrt"#, "1", ""), (#"\sqrt[3]"#, "1", ""), (#"\sqrt["#, "3", "]1"), (#"\frac1"#, "1", ""),
            (#"\frac{1}"#, "1", ""), (#"\cfrac[l]1"#, "1", ""), (#"\hat"#, "1", ""), ("x^{", "x", "}"), (#"^\frac1{"#, "1", "}"),
            ("{", "x", "}"), (#"\left("#, "x", #"\right)"#), (#"1\over"#, "1", ""), (#"1\over1^1"#, "1", ""), (#"\mathbf"#, "1", ""),
            (#"\begin{matrix}"#, "x", #"\end{matrix}"#), (#"\frac\begin{matrix}1\end{matrix}"#, "1", ""), (#"\binom 1 "#, "1", ""),
            (#"\enclose{circle}[a]"#, "1", ""),
        ])
    func hostileFormulasAreTooNested(_ open: String, _ middle: String, _ close: String) {
        #expect(LaTeXMath.isTooNested(String(repeating: open, count: 120) + middle + String(repeating: close, count: 120)))
        #expect(!LaTeXMath.isTooNested(String(repeating: open, count: 8) + middle + String(repeating: close, count: 8)))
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
