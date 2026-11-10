import SwiftUI

/// A passada de luz única pelo título da tela de boas-vindas (shader Metal `muralTitleSheen`), de 0,6 s. Toca quando `trigger`
/// muda de valor, e só então: o animador não toca ao aparecer, então o título de uma página nova (a view é recriada a cada página)
/// não repete a passada. Desligada com Reduzir Movimento (`isEnabled`): o título fica como está. O filtro fica sempre na árvore e
/// liga por `isEnabled`; trocar de ramo recriaria o título.
struct TitleSheen: ViewModifier {
    let trigger: Int
    let isEnabled: Bool
    @Environment(\.visualEffectsLevel) private var level

    /// A duração da passada, em segundos.
    static let duration: Double = 0.6

    func body(content: Content) -> some View {
        let isEnabled = isEnabled && level != .off
        return content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { content, progress in
            content.visualEffect { view, proxy in
                view.colorEffect(
                    ShaderLibrary.default.muralTitleSheen(
                        .float2(proxy.size), .float(Float(progress)), .float(0.45), .color(.accentColor)),
                    isEnabled: isEnabled && progress > 0 && progress < 1)
            }
        } keyframes: { _ in
            KeyframeTrack {
                MoveKeyframe(0.0)
                LinearKeyframe(1.0, duration: Self.duration)
            }
        }
    }
}
