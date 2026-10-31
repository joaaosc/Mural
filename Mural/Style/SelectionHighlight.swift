import SwiftUI

/// O fundo de uma marca de seleção: uma pílula translúcida na cor do rótulo (ou numa cor dada), não um bloco de destaque.
/// Vale para a linha do painel, a barra de filtros e os botões da barra de criação.
///
/// Com a janela inativa a marca fica mais fraca. Com Aumentar Contraste ganha preenchimento maior e borda: uma névoa de
/// 10 a 16% some para quem precisa do contraste.
struct SelectionHighlight<S: InsettableShape>: View {
    var shape: S
    /// Preenche com a cor de destaque da janela em vez da cor do rótulo; o contraste aumentado usa sempre a do rótulo.
    var tinted = false
    /// A opacidade com a janela ativa.
    var opacity: Double = 0.10

    @Environment(\.appearsActive) private var appearsActive
    @Environment(\.colorSchemeContrast) private var contrast

    private func fill(_ opacity: Double) -> AnyShapeStyle {
        tinted ? AnyShapeStyle(.tint.opacity(opacity)) : AnyShapeStyle(Color.primary.opacity(opacity))
    }

    static var contrastOpacity: Double { 0.16 }
    static var contrastEdgeOpacity: Double { 0.45 }

    var body: some View {
        if !appearsActive {
            shape.fill(fill(opacity / 2))
        } else if contrast == .increased {
            shape
                .fill(Color.primary.opacity(Self.contrastOpacity))
                .overlay { shape.strokeBorder(Color.primary.opacity(Self.contrastEdgeOpacity), lineWidth: 1) }
        } else {
            shape.fill(fill(opacity))
        }
    }
}
