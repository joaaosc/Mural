import SwiftUI

/// As ondas de luz do mural: a ondulação onde o conteúdo novo caiu (colar, soltar, importar) e a onda da pasta que abre ou fecha.
/// É o estado das ondas (onde, quando começa e termina, qual substitui qual); a view (`LightWaveOverlay`) só o desenha. Uma onda
/// nova substitui a anterior, e quem decide se vale tocar (nível dos efeitos, Reduzir Movimento) é quem chama.
@MainActor
@Observable
final class LightWaves {
    nonisolated struct Wave: Equatable, Sendable {
        nonisolated enum Kind: Equatable, Sendable {
            /// O conteúdo caiu no mural: o anel nasce nele e se espalha.
            case landing
            /// A pasta abre: o anel nasce no cartão dela e se espalha, como a página.
            case folderOpen
            /// A pasta fecha: o anel volta para o cartão dela.
            case folderClose
        }

        let kind: Kind
        /// Distingue duas ondas seguidas: cada uma toca de novo.
        let serial: Int
        /// O centro, em pontos da janela inteira (o mesmo espaço do foco de luz da busca).
        let center: CGPoint
        /// Quando começou, no relógio monótono (`ProcessInfo.systemUptime`).
        let startedAt: TimeInterval

        var isInward: Bool { kind == .folderClose }

        /// Até onde o anel chega, em pontos.
        var radius: Double { kind == .landing ? 280 : 460 }

        /// Se ainda vale tocar agora. Uma onda que ninguém desenhou até o fim (aba em segundo plano, tela ocupada) não aparece tarde.
        func isActive(at now: TimeInterval) -> Bool {
            now - startedAt < LightWaves.duration + LightWaves.slack
        }
    }

    /// Quanto dura uma onda, em segundos.
    nonisolated static let duration: Double = 0.5
    /// Quanto depois do fim a onda ainda vale tocar, para uma pausa de alguns quadros da tela ocupada não a perder.
    nonisolated static let slack: TimeInterval = 0.3

    private(set) var current: Wave?

    @ObservationIgnored private var serial = 0
    @ObservationIgnored private var expiry: Task<Void, Never>?

    /// Começa uma onda em `center` (pontos da janela inteira), no lugar da que tocava.
    func start(_ kind: Wave.Kind, at center: CGPoint, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        expiry?.cancel()
        serial &+= 1
        let wave = Wave(kind: kind, serial: serial, center: center, startedAt: now)
        current = wave
        // A onda termina sozinha um pouco depois do fim da animação; uma onda nova cancela esta espera.
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.duration + 0.1))
            guard !Task.isCancelled else { return }
            self?.finish(wave.serial)
        }
    }

    /// Encerra a onda `serial`; uma mais nova não é tocada.
    func finish(_ serial: Int) {
        if current?.serial == serial { current = nil }
    }

    /// A onda de uma mudança de caminho: só a pasta do mural livre que abre (do mural para ela) ou fecha (dela para o mural). Entre
    /// níveis de dentro de pastas ou de cartões, nada: a onda nasce de um cartão que está no mural.
    static func folderTransition(from previous: [Destination], to path: [Destination]) -> (kind: Wave.Kind, folderID: UUID)? {
        if previous.isEmpty, path.count == 1, case .collection(let id) = path[0] { return (.folderOpen, id) }
        if path.isEmpty, previous.count == 1, case .collection(let id) = previous[0] { return (.folderClose, id) }
        return nil
    }

    /// Onde o quadro `logical` (pontos do mural) fica na janela, pelo centro; `nil` fora da área visível.
    static func center(of logical: CGRect, in metrics: CanvasScrollMetrics, zoom: CGFloat, origin: CGPoint) -> CGPoint? {
        SearchReveal.spotlightFrame(of: logical, in: metrics, zoom: zoom, origin: origin).map { CGPoint(x: $0.midX, y: $0.midY) }
    }
}

/// O véu das ondas: UMA camada por cima da janela inteira (e das páginas abertas), com um filtro Metal ligado só enquanto uma onda
/// toca. Só existe na árvore enquanto há onda no modelo (o véu vazio por cima do mural deixava o mural sem clique para a
/// acessibilidade); não recebe cliques e não existe para a acessibilidade. Só esta view lê `waves.current`: o mural e a janela não
/// são reavaliados a cada onda.
struct LightWaveOverlay: View {
    let waves: LightWaves

    var body: some View {
        if waves.current != nil { LightWaveVeil(waves: waves) }
    }
}

/// O desenho do véu, montado só enquanto toca. Montado, a onda do modelo chega pelo `onChange(initial:)` e põe a contagem em 1.
///
/// O animador só toca quando o gatilho muda e termina parado no valor final (0): por isso o gatilho é uma contagem desta view, que
/// sobe a cada onda nova. A onda tocada é guardada à parte, para ela poder terminar no modelo sem tirar a onda do meio da animação.
private struct LightWaveVeil: View {
    let waves: LightWaves

    @Environment(\.colorScheme) private var colorScheme
    @State private var plays = 0
    @State private var playing: LightWaves.Wave?

    /// O alfa máximo do anel, por aparência: no escuro um branco sobre o mural escuro se vê com pouco; no claro a cor de destaque
    /// precisa de um pouco mais.
    private static let darkStrength: Float = 0.26
    private static let lightStrength: Float = 0.3

    var body: some View {
        let wave = playing
        let center = wave?.center ?? .zero
        let radius = Float(wave?.radius ?? 1)
        let inward: Float = wave?.isInward == true ? 1 : 0
        let isDark = colorScheme == .dark
        // No claro, clarear o papel não se vê: o anel leva a cor de destaque.
        let tone: Color = isDark ? .white : .accentColor
        let strength = isDark ? Self.darkStrength : Self.lightStrength
        Rectangle()
            .fill(.black)
            .keyframeAnimator(initialValue: 0.0, trigger: plays) { content, progress in
                content
                    .colorEffect(
                        ShaderLibrary.default.muralLightWave(
                            .float2(Float(center.x), Float(center.y)), .float(Float(progress)), .float(radius), .float(inward),
                            .float(strength), .color(tone)),
                        isEnabled: progress > 0 && progress < 1
                    )
                    .opacity(progress > 0 && progress < 1 ? 1 : 0)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    LinearKeyframe(1.0, duration: LightWaves.duration)
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: waves.current, initial: true) { _, new in
                guard let new, new.serial != playing?.serial, new.isActive(at: ProcessInfo.processInfo.systemUptime) else { return }
                playing = new
                plays &+= 1
            }
    }
}
