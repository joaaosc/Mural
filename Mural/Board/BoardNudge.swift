import CoreGraphics
import SwiftUI

/// Uma das quatro direções de mover sem arrastar, e o passo de cada caminho: ações de acessibilidade e setas do teclado.
enum NudgeDirection: CaseIterable {
    case left, right, up, down

    /// Passo das ações de acessibilidade, em pontos do mural.
    static let accessibilityStep: CGFloat = 40
    /// Passo das setas do teclado; com ⌥ vale o passo das ações.
    static let keyStep: CGFloat = 10

    init(_ direction: MoveCommandDirection) {
        switch direction {
        case .left: self = .left
        case .right: self = .right
        case .up: self = .up
        case .down: self = .down
        @unknown default: self = .down
        }
    }

    var title: String {
        switch self {
        case .left: String(localized: "Mover para a esquerda", comment: "Ação de acessibilidade: deslocar o item no mural")
        case .right: String(localized: "Mover para a direita", comment: "Ação de acessibilidade: deslocar o item no mural")
        case .up: String(localized: "Mover para cima", comment: "Ação de acessibilidade: deslocar o item no mural")
        case .down: String(localized: "Mover para baixo", comment: "Ação de acessibilidade: deslocar o item no mural")
        }
    }

    func offset(step: CGFloat) -> CGSize {
        switch self {
        case .left: CGSize(width: -step, height: 0)
        case .right: CGSize(width: step, height: 0)
        case .up: CGSize(width: 0, height: -step)
        case .down: CGSize(width: 0, height: step)
        }
    }
}

extension View {
    /// As quatro ações de mover do VoiceOver; `nil` não oferece nenhuma.
    ///
    /// Ações com nome encadeadas, e não botões dentro de `accessibilityActions`: cada botão resolvia estilo e representação de
    /// acessibilidade, e eram quatro por cartão refeitos a cada corpo do cartão, com ou sem alguém usando a ação. Encadeadas, as
    /// quatro viram um modificador só, na mesma ordem e com os mesmos nomes.
    @ViewBuilder
    func nudgeActions(_ onNudge: ((CGSize) -> Void)?) -> some View {
        if let onNudge {
            let step = NudgeDirection.accessibilityStep
            accessibilityAction(named: NudgeDirection.left.title) { onNudge(NudgeDirection.left.offset(step: step)) }
                .accessibilityAction(named: NudgeDirection.right.title) { onNudge(NudgeDirection.right.offset(step: step)) }
                .accessibilityAction(named: NudgeDirection.up.title) { onNudge(NudgeDirection.up.offset(step: step)) }
                .accessibilityAction(named: NudgeDirection.down.title) { onNudge(NudgeDirection.down.offset(step: step)) }
        } else {
            self
        }
    }
}
