import AppKit
import CoreGraphics
import Foundation
import MuralKit
import SwiftMath
import SwiftUI

/// Tamanhos em pontos usados ao desenhar fórmulas LaTeX nos blocos Markdown, acompanhando `StretchMarkdownStyle`.
public nonisolated struct MathFontMetrics: Equatable, Sendable {
    public var body: CGFloat
    public var headings: [CGFloat]

    public init(body: CGFloat, headings: [CGFloat] = []) {
        self.body = body
        self.headings = headings
    }

    public func heading(level: Int) -> CGFloat {
        guard let last = headings.last else { return body }
        let index = min(max(level, 1), headings.count) - 1
        return index < headings.count ? headings[index] : last
    }

    public static let standard = MathFontMetrics(body: 15, headings: [26, 22, 18, 15])
}

extension EnvironmentValues {
    /// Medidas em pontos para renderização de fórmulas LaTeX nesta parte da hierarquia.
    @Entry public var mathFontMetrics = MathFontMetrics.standard
}

extension View {
    /// Define os tamanhos de fonte usados pelas fórmulas LaTeX dentro desta view.
    public func mathFontMetrics(_ metrics: MathFontMetrics) -> some View {
        environment(\.mathFontMetrics, metrics)
    }
}

/// Resultado pronto de uma fórmula LaTeX rasterizada para SwiftUI (template compatível com claro, escuro, alto contraste e capas).
public nonisolated struct RenderedMathFormula: Sendable {
    public let cgImage: CGImage
    public let pointSize: CGSize
    public let scale: CGFloat
    /// Distância, em pontos, da borda inferior da imagem até a linha de base matemática.
    public let baselineFromBottom: CGFloat
}

/// Converte fórmulas LaTeX em imagens nítidas (CoreText via SwiftMath, 100% offline e sem WebView) com cache limitado.
///
/// Isolado no `@MainActor` (padrão do módulo) para usar `SwiftMath.MathImage` com segurança sob Swift 6 estrito, sem
/// recorrer a `@unchecked Sendable` nem `NSViewRepresentable` (que quebraria sob camadas e exportação de capas).
public enum LaTeXMathRenderer {
    private struct CacheKey: Hashable {
        let latex: String
        let halfPoints: Int
        let mode: LaTeXMath.DisplayMode
        let scale: Int
    }

    /// Teto de caracteres aceitos pelo motor matemático para evitar trabalho excessivo em notas gigantes ou colagens acidentais.
    private static let maximumFormulaLength = 4_096
    private static let maximumPixelDimension: CGFloat = 4_096
    private static let maximumCacheEntries = 256
    private static let padding: CGFloat = 1

    private static var cache: [CacheKey: RenderedMathFormula?] = [:]
    private static var cacheOrder: [CacheKey] = []

    /// Renderiza `formula` num `CGImage` preto com fundo transparente, pensado para `.renderingMode(.template)` no SwiftUI.
    /// Devolve `nil` quando o LaTeX é inválido ou vazio, para a interface mostrar o texto original sem perder conteúdo.
    public static func render(
        _ formula: LaTeXMath.Formula,
        fontSize: CGFloat,
        scale: CGFloat = 2
    ) -> RenderedMathFormula? {
        guard !formula.latex.isEmpty,
            formula.latex.count <= maximumFormulaLength,
            fontSize.isFinite, fontSize > 0
        else { return nil }

        let effectiveScale = max(1, min(scale.isFinite ? scale.rounded() : 2, 3))
        let clampedFontSize = min(max(fontSize, 6), 96)
        let key = CacheKey(
            latex: formula.latex,
            halfPoints: Int((clampedFontSize * 2).rounded()),
            mode: formula.mode,
            scale: Int(effectiveScale))
        if let cached = cache[key] { return cached }

        guard let vector = vectorImage(for: formula, fontSize: clampedFontSize, textColor: .black) else {
            store(nil, for: key)
            return nil
        }

        let pointSize = vector.image.size
        let pixelWidth = max(1, Int((pointSize.width * effectiveScale).rounded(.up)))
        let pixelHeight = max(1, Int((pointSize.height * effectiveScale).rounded(.up)))
        guard CGFloat(pixelWidth) <= maximumPixelDimension,
            CGFloat(pixelHeight) <= maximumPixelDimension,
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil,
                width: pixelWidth,
                height: pixelHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else {
            store(nil, for: key)
            return nil
        }

        context.scaleBy(x: effectiveScale, y: effectiveScale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        vector.image.draw(
            in: NSRect(origin: .zero, size: pointSize),
            from: .zero,
            operation: .sourceOver,
            fraction: 1)
        NSGraphicsContext.restoreGraphicsState()

        guard let cgImage = context.makeImage() else {
            store(nil, for: key)
            return nil
        }

        let rendered = RenderedMathFormula(
            cgImage: cgImage,
            pointSize: pointSize,
            scale: effectiveScale,
            baselineFromBottom: vector.baselineFromBottom)
        store(rendered, for: key)
        return rendered
    }

    /// Devolve a imagem vetorial do AppKit e a distância da linha de base para uso no PDF e no compartilhamento (`NSTextAttachment`).
    public static func vectorImage(
        for formula: LaTeXMath.Formula,
        fontSize: CGFloat,
        textColor: NSColor = .black
    ) -> (image: NSImage, baselineFromBottom: CGFloat)? {
        guard !formula.latex.isEmpty,
            formula.latex.count <= maximumFormulaLength,
            fontSize.isFinite, fontSize > 0,
            !LaTeXMath.isTooNested(formula.latex)
        else { return nil }

        let clampedFontSize = min(max(fontSize, 6), 96)
        let labelMode: MTMathUILabelMode = formula.mode == .display ? .display : .text
        var builder = MathImage(
            latex: formula.latex,
            fontSize: clampedFontSize,
            textColor: textColor,
            labelMode: labelMode,
            textAlignment: .left)
        builder.font = .latinModernFont
        builder.contentInsets = NSEdgeInsets(top: padding, left: padding, bottom: padding, right: padding)
        let (error, image, layout) = builder.asImage()
        guard error == nil,
            let image,
            let layout,
            image.size.width > padding * 2,
            image.size.height > padding * 2,
            image.size.width <= maximumPixelDimension,
            image.size.height <= maximumPixelDimension
        else { return nil }

        // Espelha o posicionamento interno de `MathImage.asImage()` para alinhar fórmulas em linha exatamente à linha de base.
        let availableHeight = image.size.height - padding * 2
        let contentHeight = max(layout.ascent + layout.descent, clampedFontSize / 2)
        let baselineFromBottom = (availableHeight - contentHeight) / 2 + layout.descent + padding
        return (image, baselineFromBottom)
    }

    /// Informa se o motor consegue compor `formula` sem erro.
    public static func canRender(_ formula: LaTeXMath.Formula, fontSize: CGFloat = 15) -> Bool {
        render(formula, fontSize: fontSize) != nil
    }

    private static func store(_ value: RenderedMathFormula?, for key: CacheKey) {
        if cache[key] == nil {
            cacheOrder.append(key)
            if cacheOrder.count > maximumCacheEntries {
                let oldest = cacheOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
        cache[key] = value
    }
}
