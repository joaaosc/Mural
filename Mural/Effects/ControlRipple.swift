import SwiftUI

/// Um clique numa barra flutuante: onde foi (em pontos da barra), qual é e quando começou. É o estado da onda; a view
/// (`ControlRipple`) só a desenha. Um clique novo substitui o anterior (uma onda por barra, nunca uma por botão), e cada um toca de novo
/// do zero.
nonisolated struct ClickRipple: Equatable, Sendable {
    /// Distingue dois cliques seguidos no mesmo ponto: cada um toca de novo.
    let serial: Int
    /// O ponto do clique, em pontos do quadro da barra.
    let origin: CGPoint
    /// Quando começou, no relógio monótono (`ProcessInfo.systemUptime`).
    let startedAt: TimeInterval

    /// A onda toda, em segundos (abaixo do teto de 0,5 s dos efeitos transitórios).
    static let duration: TimeInterval = 0.45

    /// Se a onda ainda está no ar em `now`.
    func isActive(at now: TimeInterval) -> Bool {
        now - startedAt < Self.duration
    }

    /// A onda do clique seguinte, que substitui esta.
    func replaced(byClickAt origin: CGPoint, now: TimeInterval) -> ClickRipple {
        ClickRipple(serial: serial &+ 1, origin: origin, startedAt: now)
    }

    /// A primeira onda de uma barra.
    static func first(at origin: CGPoint, now: TimeInterval) -> ClickRipple {
        ClickRipple(serial: 1, origin: origin, startedAt: now)
    }
}

/// A onda de luz curta que nasce no ponto do clique numa barra flutuante e morre dentro da forma dela (shader Metal
/// `muralControlRipple`).
///
/// É UMA camada por barra, não por botão: o toque vem de um `SpatialTapGesture` em paralelo (`simultaneousGesture`), então os botões
/// continuam recebendo o clique como sempre. O vidro da barra é do sistema e não passa por filtro: a onda é uma forma própria,
/// preenchida na mesma forma da barra e por cima dela, que só existe na árvore enquanto toca (`TransientLayer`: sem cliques e fora da
/// acessibilidade). O filtro multiplica pelo alfa da forma, então a onda nunca passa da borda.
///
/// O gancho é uma linha na barra: `.controlRipple(in: .capsule)`, depois do `glassEffect`.
struct ControlRipple<ShapeType: Shape>: ViewModifier {
    let shape: ShapeType

    private let effects = TransientEffects()
    @Environment(\.colorScheme) private var colorScheme
    @State private var ripple: ClickRipple?

    func body(content: Content) -> some View {
        let origin = ripple?.origin ?? .zero
        let isDark: Float = colorScheme == .dark ? 1 : 0
        content
            // Com o efeito desligado o gesto nem entra (`.subviews` deixa só os gestos dos botões).
            .simultaneousGesture(
                SpatialTapGesture().onEnded { start(at: $0.location) }, including: effects.isAllowed ? .all : .subviews
            )
            .transientLayer(trigger: ripple?.serial, duration: ClickRipple.duration, isAllowed: effects.isAllowed) {
                time in
                let progress = Float(time / ClickRipple.duration)
                shape
                    .fill(.black)
                    .visualEffect { [origin, isDark] view, proxy in
                        view.colorEffect(
                            ShaderLibrary.default.muralControlRipple(
                                .float2(proxy.size), .float2(origin), .float(progress), .float(isDark), .color(.accentColor)))
                    }
            }
    }

    private func start(at point: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        ripple = ripple?.replaced(byClickAt: point, now: now) ?? .first(at: point, now: now)
    }
}

extension View {
    /// A onda de luz do clique, na forma `shape` da barra (a mesma do vidro dela).
    func controlRipple<ShapeType: Shape>(in shape: ShapeType) -> some View {
        modifier(ControlRipple(shape: shape))
    }
}
