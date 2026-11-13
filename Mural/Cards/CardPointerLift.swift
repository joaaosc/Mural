import SwiftUI

/// A elevação discreta de um cartão Grande ou Extra enquanto o ponteiro está em cima: escala de 2 % e uma sombra um pouco maior.
/// Cartão Normal não passa por aqui (`isActive == false` devolve o conteúdo sem nenhum efeito), então não paga camada de sombra
/// nem animação. O estado do ponteiro é do próprio cartão (`CardButton`), nunca do mural. Com Reduzir Movimento não há escala,
/// só a sombra.
///
/// A troca de ramo acontece só quando a pessoa muda o passo de tamanho do cartão (uma ação rara), não a cada passada do ponteiro.
struct CardPointerLift: ViewModifier {
    let isActive: Bool
    let isHovering: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isActive {
            content
                .scaleEffect(isHovering && !reduceMotion ? 1.02 : 1)
                .shadow(color: .black.opacity(isHovering ? 0.16 : 0), radius: isHovering ? 9 : 0, y: isHovering ? 4 : 0)
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isHovering)
        } else {
            content
        }
    }
}
