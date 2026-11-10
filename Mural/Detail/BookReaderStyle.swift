import Foundation

/// A folha de estilo que o APP põe em cada capítulo do livro: papel e tinta (o do tema do mural, sépia ou escuro), a fonte e a
/// entrelinha do menu "Aa" (só quando a pessoa escolhe uma; "Original" deixa as da editora), o tamanho do texto da página e as colunas que dividem o capítulo em páginas.
///
/// As regras levam `!important` para valer sobre as do livro (que chegam depois, no `<head>` dele). A margem lateral de cada
/// página é metade do vão entre as colunas, então uma página dupla ocupa exatamente a largura visível e virar a página é rolar
/// essa largura inteira (`BookPagination`).
struct BookReaderStyle: Equatable {
    var look: ReadingPaperLook
    /// `nil` = fonte da editora: nenhuma regra `font-family` (nem a do código) é escrita.
    var fontDesign: ReadingFontDesign?
    /// `nil` = entrelinha da editora: nenhuma regra `line-height` é escrita.
    var lineSpacing: ReadingLineSpacing?
    var textScale: Double
    var pagesPerSpread: Int

    /// Tamanho do texto do livro na escala 1, em pixels CSS.
    static let baseFontSize = 18.0
    static let sideMargin = 32
    static let verticalMargin = 40

    var css: String {
        let fontSize = (Self.baseFontSize * (textScale.isFinite ? textScale : 1)).rounded()
        let ink = Self.css(look.ink, opacity: look.inkOpacity)
        return """
            :root { color-scheme: \(look.isDark ? "dark" : "light") !important; }
            html {
              box-sizing: border-box !important; height: 100vh !important; margin: 0 !important;
              padding: \(Self.verticalMargin)px \(Self.sideMargin)px !important;
              column-count: \(max(1, pagesPerSpread)) !important; column-gap: \(2 * Self.sideMargin)px !important;
              column-fill: auto !important; overflow: hidden !important;
              background: \(Self.css(look.paper)) !important; color: \(ink) !important;
              font-size: \(Int(fontSize))px !important; -webkit-text-size-adjust: none !important;
            }
            body { margin: 0 !important; padding: 0 !important; background: transparent !important; color: inherit !important; }
            body, body * { color: inherit !important; background-color: transparent !important;\(bodyTypography) }
            \(codeRule)
            a { text-decoration: underline !important; }
            ::highlight(mural-find) { background-color: rgb(255, 214, 10); color: rgb(0, 0, 0); }
            img, svg, video {
              max-width: 100% !important; max-height: calc(100vh - \(2 * Self.verticalMargin)px) !important;
              object-fit: contain !important; break-inside: avoid !important;
            }
            """
    }

    /// Fonte e entrelinha impostas ao texto; vazio no que ficou em "Original".
    private var bodyTypography: String {
        var rules = ""
        if let fontDesign { rules += " font-family: \(fontDesign.cssFamily) !important;" }
        if let lineSpacing { rules += " line-height: \(lineSpacing.cssLineHeight) !important;" }
        return rules
    }

    /// O código segue em monoespaçado só quando o app impõe a fonte; na fonte da editora, a do código dela.
    private var codeRule: String {
        fontDesign == nil ? "" : "code, kbd, pre, samp, tt, code *, pre * { font-family: ui-monospace, Menlo, monospace !important; }"
    }

    private static func css(_ color: PaletteRGB, opacity: Double? = nil) -> String {
        func channel(_ value: Double) -> Int { Int((min(max(value.isFinite ? value : 1, 0), 1) * 255).rounded()) }
        let components = "\(channel(color.red)), \(channel(color.green)), \(channel(color.blue))"
        return opacity.map { "rgba(\(components), \($0))" } ?? "rgb(\(components))"
    }
}
