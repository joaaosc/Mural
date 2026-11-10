import SwiftUI

/// O brilho que cruza a capa do livro uma vez (`muralBookGlint`). O filtro só liga enquanto toca (`isEnabled`): em repouso o cartão
/// continua no mesmo ramo, sem filtro nenhum. O animador só toca quando `plays` muda e termina parado no valor final; cada toque
/// recomeça do zero.
struct BookGlintEffect: ViewModifier {
    /// Quantas vezes o ponteiro já pousou no cartão; sobe a cada pouso que vale tocar.
    let plays: Int
    /// O tamanho da capa em pontos (o filtro mede a faixa por ele).
    let size: CGSize
    /// Falso com Reduzir Movimento.
    let isEnabled: Bool
    @Environment(\.visualEffectsLevel) private var level

    /// Dentro do teto de 0,6 s dos efeitos do mural.
    static let duration = 0.55

    func body(content: Content) -> some View {
        let isEnabled = isEnabled && level != .off
        return content.keyframeAnimator(initialValue: 0.0, trigger: plays) { [size, isEnabled] content, progress in
            content.colorEffect(
                ShaderLibrary.default.muralBookGlint(.float2(size), .float(Float(progress))),
                isEnabled: isEnabled && progress > 0 && progress < 1)
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(0.0)
                LinearKeyframe(1.0, duration: Self.duration)
            }
        }
    }
}
