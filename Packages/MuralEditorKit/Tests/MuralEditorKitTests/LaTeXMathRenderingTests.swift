import AppKit
import CoreGraphics
import Foundation
import MuralKit
import StretchText
import StretchTextUI
import SwiftUI
import Testing

@testable import MuralEditorKit

@Suite("Renderização de fórmulas LaTeX")
@MainActor
struct LaTeXMathRenderingTests {
    @Test("As quatro fórmulas do mural 16 renderizam sem erro e com pixels visíveis")
    func rendersMural16Formulas() {
        let formulas: [(String, LaTeXMath.DisplayMode)] = [
            (#"GM = KB + \frac{I_T}{\nabla} - KG = 0.54 + 1.68 - 1.04 = 1.18\,\mathrm{m}"#, .display),
            (#"C_B = \frac{\nabla}{L_{WL}\,B_{WL}\,T_C} = \frac{4.73}{9.60 \times 3.10 \times 0.42} = 0.38"#, .display),
            (#"\mathit{Fn} = \frac{V}{\sqrt{g\,L_{WL}}} = \frac{3.86}{\sqrt{9.81 \times 9.60}} = 0.40"#, .display),
            (#"RM(\varphi) = \Delta\,g\,GZ(\varphi)"#, .display),
            (#"\varphi"#, .inline),
            (#"128^\circ"#, .inline),
        ]

        for (latex, mode) in formulas {
            let formula = LaTeXMath.Formula(latex: latex, mode: mode, raw: mode == .display ? "$$\(latex)$$" : "$\(latex)$")
            let rendered = LaTeXMathRenderer.render(formula, fontSize: 16, scale: 2)
            #expect(rendered != nil, "Falhou ao renderizar: \(latex)")
            if let rendered {
                #expect(rendered.pointSize.width > 4)
                #expect(rendered.pointSize.height > 4)
                #expect(Self.hasNonTransparentPixels(rendered.cgImage))
            }
        }
    }

    @Test("Fórmula inválida devolve nil e preserva o texto original como fallback")
    func invalidLatexReturnsNilAndFallsBackToRawText() {
        let invalid = LaTeXMath.Formula(latex: #"\comandoInexistente{1}"#, mode: .inline, raw: #"$\comandoInexistente{1}$"#)
        let rendered = LaTeXMathRenderer.render(invalid, fontSize: 15, scale: 2)
        #expect(rendered == nil)

        let spoken = LaTeXMarkdownBlockView.spokenPlainText(for: #"Teste $\comandoInexistente{1}$ fim"#)
        #expect(spoken == #"Teste $\comandoInexistente{1}$ fim"#)
    }

    @Test("R$ 5 e R$ 10 não ativa layout de fórmulas nem gera imagem matemática")
    func currencyDoesNotActivateMarkdownRowsForShortNote() {
        let fold = NoteFolding.unfolded("O café custou R$ 5 e o bolo R$ 10.")
        let rows = MarkdownRows(fold)
        #expect(rows == nil)
    }

    @Test("Nota curta com fórmula ativa MarkdownRows e mantém texto falável para VoiceOver")
    func mathActivatesMarkdownRowsAndProducesVoiceOverLabel() {
        let text = "A banda $\\varphi$ chega a $128^\\circ$."
        let fold = NoteFolding.unfolded(text)
        let rows = MarkdownRows(fold)
        #expect(rows != nil)

        let spoken = LaTeXMarkdownBlockView.spokenPlainText(for: text)
        #expect(spoken.contains("φ"))
        #expect(spoken.contains("128°"))
        #expect(spoken.contains("\\") == false)
    }

    @Test("Negrito e link em volta de uma fórmula não deixam os sinais do Markdown à vista nem na fala")
    func markdownAroundFormulaIsSpokenClean() {
        #expect(LaTeXMarkdownBlockView.spokenPlainText(for: "**valor $x$ aqui**") == "valor x aqui")
        #expect(LaTeXMarkdownBlockView.spokenPlainText(for: "[veja $x$](https://example.org)") == "veja x")
        #expect(LaTeXMarkdownBlockView.spokenPlainText(for: "[guia](https://example.org/$x$/a) e $y$") == "guia e y")
    }

    @Test("Fórmula dentro de um link fica escrita, na cor do link; fora dele é desenhada na cor do texto")
    func formulaInsideLinkStaysText() throws {
        let link = try #require(Self.snapshot(text: "[$x$](https://example.org)", scheme: .light))
        let plain = try #require(Self.snapshot(text: "$x$", scheme: .light))
        #expect(Self.hasColoredPixels(link))
        #expect(!Self.hasColoredPixels(plain))
    }

    @Test("Fórmula com centenas de níveis é recusada antes de chegar ao motor", .timeLimit(.minutes(1)))
    func deeplyNestedFormulaIsRefused() {
        for (open, close) in [(#"\sqrt{"#, "}"), (#"\sqrt"#, ""), (#"\frac1"#, ""), ("{", "}"), ("x^{", "}"), (#"\hat"#, "")] {
            let count = 4_095 / (open.count + close.count)
            let latex = String(repeating: open, count: count) + "1" + String(repeating: close, count: count)
            #expect(LaTeXMathRenderer.render(.init(latex: latex, mode: .inline, raw: latex), fontSize: 15) == nil, "\(open)")
            #expect(LaTeXMathRenderer.vectorImage(for: .init(latex: latex, mode: .inline, raw: latex), fontSize: 15) == nil, "\(open)")
        }
        let deepest = String(repeating: #"\sqrt{"#, count: 32) + "1" + String(repeating: "}", count: 32)
        #expect(LaTeXMathRenderer.render(.init(latex: deepest, mode: .inline, raw: deepest), fontSize: 15) != nil)
    }

    @Test("O realce da busca e o marca-texto atravessam a fórmula nas posições do texto original")
    func highlightsKeepPositions() {
        var style = StretchMarkdownStyle()
        style.highlightColor = .yellow
        style.currentHighlightColor = .orange
        let text = #"**um** $a==b$ dois ==área $a==\pi r$ certa== quatro"#
        // O texto da busca: sem os asteriscos e sem o par de `==` do marca-texto; o da fórmula é dela.
        let plain = Array(#"um $a==b$ dois área $a==\pi r$ certa quatro"#)
        for (color, word) in [(Color.yellow, "dois"), (.orange, "certa"), (.yellow, "quatro")] {
            let start = String(plain).distance(from: String(plain).startIndex, to: String(plain).range(of: word)!.lowerBound)
            let mark = ReadingHighlight(block: 0, range: start..<(start + word.count), isCurrent: color == .orange)
            let (content, formulas) = MarkdownMathInline.attributed(text, style: style, highlights: [mark])
            #expect(formulas.map(\.latex) == ["a==b", #"a==\pi r"#])
            let painted = content.runs.filter { $0.swiftUI.backgroundColor == color }.map { String(content[$0.range].characters) }
            #expect(painted.joined() == word)
        }
    }

    @Test("Modo claro e modo escuro adaptam a cor da fórmula via template")
    func rendersVisibleContentInLightAndDarkAppearances() {
        let formulaText = #"$$GM = KB + \frac{I_T}{\nabla} - KG = 1.18\,\mathrm{m}$$"#
        let light = Self.snapshot(text: formulaText, scheme: .light)
        let dark = Self.snapshot(text: formulaText, scheme: .dark)
        #expect(light != nil)
        #expect(dark != nil)
        if let light, let dark {
            let lightAverage = Self.averageLuminance(light)
            let darkAverage = Self.averageLuminance(dark)
            // No claro o fundo é claro (alta luminância) e no escuro é escuro (baixa luminância), e ambos desenham a equação.
            #expect(lightAverage > 0.7)
            #expect(darkAverage < 0.3)
            #expect(Self.hasContrastVariation(light))
            #expect(Self.hasContrastVariation(dark))
        }
    }

    private static func snapshot(text: String, scheme: ColorScheme) -> CGImage? {
        let view = MarkdownPreview(text: text)
            .mathFontMetrics(.standard)
            .foregroundStyle(scheme == .dark ? Color.white : Color.black)
            .padding(16)
            .frame(width: 480, alignment: .leading)
            .background(scheme == .dark ? Color.black : Color.white)
            .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        return renderer.cgImage
    }

    private static func hasNonTransparentPixels(_ image: CGImage) -> Bool {
        guard let data = rgbaBytes(of: image) else { return false }
        for index in stride(from: 3, to: data.count, by: 4) where data[index] > 16 {
            return true
        }
        return false
    }

    private static func hasColoredPixels(_ image: CGImage) -> Bool {
        guard let data = rgbaBytes(of: image) else { return false }
        for start in stride(from: 0, to: data.count, by: 4) {
            let pixel = data[start..<start + 3]
            if let highest = pixel.max(), let lowest = pixel.min(), highest - lowest > 60 { return true }
        }
        return false
    }

    private static func averageLuminance(_ image: CGImage) -> Double {
        guard let data = rgbaBytes(of: image), !data.isEmpty else { return 0 }
        var sum = 0.0
        let count = data.count / 4
        for index in stride(from: 0, to: data.count, by: 4) {
            let r = Double(data[index]) / 255
            let g = Double(data[index + 1]) / 255
            let b = Double(data[index + 2]) / 255
            sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
        }
        return sum / Double(count)
    }

    private static func hasContrastVariation(_ image: CGImage) -> Bool {
        guard let data = rgbaBytes(of: image), !data.isEmpty else { return false }
        var minLum = 1.0
        var maxLum = 0.0
        for index in stride(from: 0, to: data.count, by: 4) {
            let lum = 0.2126 * Double(data[index]) / 255 + 0.7152 * Double(data[index + 1]) / 255 + 0.0722 * Double(data[index + 2]) / 255
            minLum = min(minLum, lum)
            maxLum = max(maxLum, lum)
        }
        return (maxLum - minLum) > 0.5
    }

    private static func rgbaBytes(of image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: &bytes, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }
}
