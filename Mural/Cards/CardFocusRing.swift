import AppKit
import SwiftUI

/// O contorno de foco do cartão com o Teclado Completo ligado. O mural desliga o anel do sistema (`focusEffectDisabled`), que
/// valeria também para os cartões; este contorno o devolve só a eles, e só para quem anda com Tab: o foco que fica no cartão depois
/// de abri-lo e voltar com o mouse pareceria uma seleção. Sem o Teclado Completo os botões não recebem foco e o foco mais próximo
/// é o do mural: sem a checagem, todos os cartões acenderiam. Fica numa view própria para só ela depender do foco, sem refazer o
/// cartão.
struct CardFocusRing: View {
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        if isFocused && KeyboardNavigation.shared.isActive && NSApp.isFullKeyboardAccessEnabled {
            RoundedRectangle(cornerRadius: Theme.cardCorner)
                .strokeBorder(.tint, lineWidth: 2)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
