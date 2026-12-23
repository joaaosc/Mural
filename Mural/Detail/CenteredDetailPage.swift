import MuralKit
import SwiftUI

extension View {
    /// Página centrada (áudio, arquivo, cartão de app): fica no meio quando cabe e rola quando a janela é baixa demais, em vez de
    /// cortar o que passa. Margens laterais de `ReadingLayout.centeredPageMargin`; em cima e embaixo, folga para o botão Voltar e
    /// a pílula de ações, que ficam por cima da página.
    func centeredDetailPage() -> some View { modifier(CenteredDetailPage()) }
}

private struct CenteredDetailPage: ViewModifier {
    @Environment(\.readingLayout) private var layout

    func body(content: Content) -> some View {
        ScrollView {
            content
                .padding(.horizontal, layout.centeredPageMargin)
                .padding(.top, 70)
                .padding(.bottom, 80)
                .frame(maxWidth: .infinity)
        }
        // Só o alinhamento do conteúdo menor que a janela; a rolagem começa do alto, com o título à vista.
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .discreetScrollIndicators()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
