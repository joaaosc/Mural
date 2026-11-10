import SwiftUI

/// A cor sólida do mural sob a barra da janela, só com "Reduzir transparência" ligado: o mural passa por baixo da barra sem faixa, e
/// com a opção ligada os grupos de botões ficam opacos e os cartões apareceriam nítidos pelos vãos entre eles. Desligada, não desenha
/// nada: os cartões passam por baixo da barra e só o vidro dos grupos os desfoca.
struct ReducedTransparencyBarBackdrop: View {
    /// Altura da barra da janela por cima desta view (medida por quem a usa); 0 (sem barra) não desenha nada.
    let inset: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency, inset > 0 {
            Theme.canvas
                .frame(height: inset)
                // A view fica na área segura, abaixo da barra: a cor sobe até a borda da janela, sob ela. Presa ao alto de um quadro
                // que ocupa a altura toda, para o `ignoresSafeArea` não esticar a própria cor.
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
