import AppKit
import StretchTextUI
import SwiftUI

extension StretchMarkdownStyle {
    /// Página de leitura da nota: corpo e títulos serifados, como o texto corrido do Buvard.
    static let notePage = makeNotePage(scale: 1, design: .serif)

    /// Texto de abertura das listas, acima dos itens.
    static let checklistIntro = makeChecklistIntro(scale: 1)

    /// Página da nota na escala do texto escolhida com ⌘= (`detailTextScale`) e na fonte do menu "Aa"; na escala 1 com serifa, a
    /// `notePage`.
    static func notePage(scale: Double, design: ReadingFontDesign = .serif) -> StretchMarkdownStyle {
        scale == 1 && design == .serif ? notePage : makeNotePage(scale: scale, design: design)
    }

    /// Abertura da lista na escala do texto; na escala 1, a `checklistIntro`.
    static func checklistIntro(scale: Double) -> StretchMarkdownStyle {
        scale == 1 ? checklistIntro : makeChecklistIntro(scale: scale)
    }

    private static func makeNotePage(scale: Double, design: ReadingFontDesign) -> StretchMarkdownStyle {
        let design = design.swiftUIDesign
        return StretchMarkdownStyle(
            body: .detail(.title3, design: design, scale: scale),
            headings: [
                .detail(.title, design: design, scale: scale).bold(), .detail(.title2, design: design, scale: scale).bold(),
                .detail(.title3, design: design, scale: scale).bold(), .detail(.headline, design: design, scale: scale),
            ],
            code: .detail(.callout, design: .monospaced, scale: scale),
            blockSpacing: 14 * scale,
            indent: 22 * scale,
            markColor: readingMark,
            highlightColor: readingFound,
            currentHighlightColor: readingCurrentFound)
    }

    private static func makeChecklistIntro(scale: Double) -> StretchMarkdownStyle {
        StretchMarkdownStyle(
            body: .detail(.body, weight: .medium, scale: scale),
            headings: [.detail(.headline, scale: scale)],
            code: .detail(.callout, scale: scale).monospaced(),
            blockSpacing: 8 * scale,
            indent: 16 * scale,
            markColor: readingMark)
    }

    /// Miniatura do cartão: fontes fixas e pequenas, porque o cartão é uma
    /// miniatura da página, não texto para leitura.
    static let paperCard = StretchMarkdownStyle(
        body: .system(size: 5.5),
        headings: [.system(size: 7, weight: .semibold), .system(size: 6.5, weight: .semibold), .system(size: 6, weight: .semibold)],
        code: .system(size: 5.5, design: .monospaced),
        blockSpacing: 3,
        indent: 6,
        markColor: readingMark)

    // MARK: Marca-texto e achados da busca

    /// Fundo do `==trecho==`: o amarelo do sistema, mais firme no claro e mais contido no escuro, para o texto continuar legível
    /// nos dois (o preto do claro e o branco do escuro seguem sendo a cor do texto, nunca a do fundo).
    static let readingMark = tint({ .systemYellow }, light: 0.45, dark: 0.32)

    /// Fundo dos achados da busca. Laranja, e não o amarelo do marca-texto: o achado não pode parecer uma marca da pessoa.
    static let readingFound = tint({ .systemOrange }, light: 0.28, dark: 0.30)

    /// Fundo do achado selecionado: o mesmo laranja, bem mais forte, sem esconder o texto.
    static let readingCurrentFound = tint({ .systemOrange }, light: 0.62, dark: 0.58)

    /// A cor do sistema com a opacidade de cada aparência. Resolvida a cada desenho: acompanha a troca de claro e escuro.
    private static func tint(_ base: @escaping @Sendable () -> NSColor, light: Double, dark: Double) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return base().withAlphaComponent(isDark ? dark : light)
            })
    }
}
