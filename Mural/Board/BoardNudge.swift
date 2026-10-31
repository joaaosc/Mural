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
        case .left: "Mover para a esquerda"
        case .right: "Mover para a direita"
        case .up: "Mover para cima"
        case .down: "Mover para baixo"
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
    @ViewBuilder
    func nudgeActions(_ onNudge: ((CGSize) -> Void)?) -> some View {
        if let onNudge {
            accessibilityActions {
                ForEach(NudgeDirection.allCases, id: \.self) { direction in
                    Button(direction.title) { onNudge(direction.offset(step: NudgeDirection.accessibilityStep)) }
                }
            }
        } else {
            self
        }
    }
}
