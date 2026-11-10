import SwiftUI

/// O foco de luz de quando a busca leva a um cartão: qual cartão, onde ele está na tela e quando o foco começa e termina. É o
/// estado da revelação; a view (`RevealSpotlightOverlay`) só o desenha. Um foco novo substitui o anterior, e com Reduzir Movimento
/// não há foco nenhum (o estado final de um efeito que entra e sai é a tela sem ele; o cartão continua marcado e no meio).
@MainActor
@Observable
final class RevealSpotlight {
    nonisolated struct Focus: Equatable, Sendable {
        /// Distingue dois focos seguidos no mesmo cartão: cada um toca de novo.
        let serial: Int
        /// O cartão (ou texto livre) alvo.
        let target: UUID
        /// O quadro do alvo em pontos da área inteira do mural (a que passa sob a barra e a lista), já com a folga do recorte.
        let frame: CGRect
        /// Quando começou, no relógio monótono (`ProcessInfo.systemUptime`).
        let startedAt: TimeInterval

        /// Se ainda vale tocar agora. Um foco que ninguém desenhou até o fim (aba em segundo plano, tela ocupada) não aparece tarde.
        func isActive(at now: TimeInterval) -> Bool {
            now - startedAt < RevealSpotlight.duration + RevealSpotlight.slack
        }
    }

    /// Entrar, ficar e sair: 0,18 + 0,2 + 0,22 s (`RevealSpotlightOverlay`).
    nonisolated static let duration: TimeInterval = 0.6
    /// Quanto depois do fim o foco ainda vale tocar, para uma pausa de alguns quadros da tela ocupada não o perder.
    nonisolated static let slack: TimeInterval = 0.3
    /// A folga do recorte em volta do cartão, em pontos: a sombra e o anel de marcação ficam dentro dele.
    nonisolated static let inset: CGFloat = 6

    private(set) var focus: Focus?

    @ObservationIgnored private var serial = 0
    @ObservationIgnored private var expiry: Task<Void, Never>?

    /// Começa o foco no cartão `target`, cujo quadro na tela é `frame` (sem a folga: ela é somada aqui). Substitui o anterior.
    /// Sem foco com Reduzir Movimento ou com um quadro vazio.
    func start(
        target: UUID, frame: CGRect, reduceMotion: Bool, now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        expiry?.cancel()
        expiry = nil
        guard !reduceMotion, frame.width > 0, frame.height > 0 else {
            focus = nil
            return
        }
        serial &+= 1
        let current = serial
        focus = Focus(
            serial: current, target: target, frame: frame.insetBy(dx: -Self.inset, dy: -Self.inset), startedAt: now)
        // O foco termina sozinho um pouco depois do fim da animação; um foco novo cancela esta espera.
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.duration + 0.1))
            guard !Task.isCancelled else { return }
            self?.finish(current)
        }
    }

    /// Encerra o foco `serial`; um mais novo não é tocado.
    func finish(_ serial: Int) {
        if focus?.serial == serial { focus = nil }
    }
}

/// O véu do foco de luz: UMA camada por cima do mural (nunca por cartão), com um filtro Metal ligado só enquanto toca. Fica sempre
/// na mesma árvore (sem `if`), não recebe cliques e não existe para a acessibilidade.
///
/// O animador só toca quando o gatilho muda e termina parado no valor final (0): por isso o gatilho é uma contagem desta view,
/// que sobe a cada foco novo. O quadro tocado é guardado à parte, para o foco poder terminar no modelo sem tirar o quadro do
/// meio da animação.
struct RevealSpotlightOverlay: View {
    let spotlight: RevealSpotlight?
    /// O mural livre passa sob a barra e a lista, e o véu o acompanha (o quadro vem em pontos da área inteira); a pasta aberta não: o
    /// véu fica no quadro da própria rolagem.
    var extendsUnderBars = true

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var plays = 0
    @State private var playing: RevealSpotlight.Focus?

    /// A largura da borda suave do recorte, em pontos. Fora do ator principal: o animador de quadros a lê num fecho `Sendable`.
    nonisolated private static let feather: Float = 44
    /// O raio do recorte em volta do cartão (o canto do cartão mais a folga).
    nonisolated private static let radius: Float = 16

    var body: some View {
        // A sombra sai da cor do mural no tema, já resolvida para a aparência (uma cor fixa, como no esmaecer dos cartões).
        let shade = Theme.canvas(for: PaletteAppearance(colorScheme: colorScheme, contrast: contrast))
        // Discreto: no escuro o mural já é escuro, então o véu precisa de um pouco mais para se notar.
        let dim: Float = colorScheme == .dark ? 0.3 : 0.15
        let frame = playing?.frame ?? .zero
        Rectangle()
            .fill(.black)
            .keyframeAnimator(initialValue: 0.0, trigger: plays) { content, amount in
                // Curva suave na entrada e na saída; em repouso (0) o filtro fica desligado (`isEnabled`, sem trocar de ramo) e a
                // camada nem é desenhada.
                let eased = Float(amount * amount * (3 - 2 * amount))
                content
                    .colorEffect(
                        ShaderLibrary.default.muralRevealSpotlight(
                            .float4(Float(frame.minX), Float(frame.minY), Float(frame.width), Float(frame.height)),
                            .float(Self.radius), .float(Self.feather), .float(dim * eased), .color(shade)),
                        isEnabled: amount > 0
                    )
                    .opacity(amount > 0 ? 1 : 0)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    LinearKeyframe(1.0, duration: 0.18)
                    LinearKeyframe(1.0, duration: 0.2)
                    LinearKeyframe(0.0, duration: 0.22)
                }
            }
            .ignoresSafeArea(edges: extendsUnderBars ? .all : [])
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: spotlight?.focus, initial: true) { _, new in
                guard let new, new.serial != playing?.serial, new.isActive(at: ProcessInfo.processInfo.systemUptime) else { return }
                playing = new
                plays &+= 1
            }
    }
}
