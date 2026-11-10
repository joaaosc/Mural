import AppKit
import SwiftUI

extension EnvironmentValues {
    /// Multiplicador das fontes da página do cartão (⌘= e ⌘− no texto). 1 fora da página.
    @Entry var detailTextScale: Double = 1
}

extension Font {
    /// Um estilo de texto do sistema multiplicado pela escala da página.
    ///
    /// Na escala 1 devolve o próprio estilo semântico (`.system(style)`): a página fica idêntica à de antes e acompanha o
    /// tamanho de texto que o sistema escolher. Fora dela, parte do tamanho que o macOS dá ao estilo (`NSFont.preferredFont`)
    /// e multiplica; no macOS o `dynamicTypeSize` não muda o tamanho das fontes, então nada do sistema se perde.
    static func detail(
        _ style: Font.TextStyle, design: Font.Design? = nil, weight: Font.Weight? = nil, scale: Double
    ) -> Font {
        guard scale != 1 else { return .system(style, design: design, weight: weight) }
        return .system(
            size: DetailTextSize.base(for: style) * scale, weight: weight ?? DetailTextSize.defaultWeight(for: style),
            design: design)
    }
}

/// Tamanhos de partida dos estilos de texto no macOS.
enum DetailTextSize {
    static func base(for style: Font.TextStyle) -> CGFloat {
        NSFont.preferredFont(forTextStyle: nsStyle(for: style)).pointSize
    }

    /// O título de seção do macOS é negrito; os outros estilos são regulares.
    static func defaultWeight(for style: Font.TextStyle) -> Font.Weight? {
        style == .headline ? .bold : nil
    }

    private static func nsStyle(for style: Font.TextStyle) -> NSFont.TextStyle {
        switch style {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .body: .body
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        @unknown default: .body
        }
    }
}

/// Aplica `Font.detail` com a escala do ambiente.
private struct DetailFont: ViewModifier {
    let style: Font.TextStyle
    let design: Font.Design?
    let weight: Font.Weight?

    @Environment(\.detailTextScale) private var scale

    func body(content: Content) -> some View {
        content.font(.detail(style, design: design, weight: weight, scale: scale))
    }
}

extension View {
    /// Fonte de texto da página do cartão, que cresce com ⌘=.
    func detailFont(_ style: Font.TextStyle, design: Font.Design? = nil, weight: Font.Weight? = nil) -> some View {
        modifier(DetailFont(style: style, design: design, weight: weight))
    }
}

/// Mantém o mesmo trecho no alto da página quando a escala do texto ou a largura da coluna mudam.
///
/// A posição de leitura guardada (`ReadingPosition.item`) é um Y absoluto: com letras maiores, ou com a coluna mais
/// estreita, o mesmo Y cairia noutro parágrafo. A cada mudança de geometria da rolagem, compara a escala e a largura da
/// coluna de agora com as da última medida: se alguma mudou e a altura nova do conteúdo já chegou, devolve o Y que mostra
/// a mesma fração do texto, que a página rola e grava como posição nova. Mudança de altura com a mesma escala e a mesma
/// largura (imagem que carrega, item marcado) não move nada: o texto acima do alto não foi refeito.
/// Tudo sai da medida anterior e da nova, na mesma chamada: não depende da ordem entre o `onChange` e a rolagem.
struct TextScaleAnchor {
    private var measuredScale: Double?
    private var measuredWidth: CGFloat?
    private var measuredLayoutKey = 0

    /// `layoutKey` muda quando algo além da escala e da largura refaz o texto (fonte e entrelinha do menu "Aa").
    mutating func update(
        scale: Double, columnWidth: CGFloat = 0, layoutKey: Int = 0, oldVisibleMinY: CGFloat, oldContentHeight: CGFloat,
        newContentHeight: CGFloat
    ) -> CGFloat? {
        guard let measuredScale, let measuredWidth,
            measuredScale != scale || abs(measuredWidth - columnWidth) > 0.5 || measuredLayoutKey != layoutKey,
            oldContentHeight > 0
        else {
            measuredScale = scale
            measuredWidth = columnWidth
            measuredLayoutKey = layoutKey
            return nil
        }
        // A escala, a largura ou o layout mudou, mas o texto ainda não foi refeito: espera a próxima medida.
        guard newContentHeight > 0, abs(newContentHeight - oldContentHeight) > 0.5 else { return nil }
        self.measuredScale = scale
        self.measuredWidth = columnWidth
        measuredLayoutKey = layoutKey
        return max(0, oldVisibleMinY) / oldContentHeight * newContentHeight
    }
}
