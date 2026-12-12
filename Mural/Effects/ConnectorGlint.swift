import SwiftUI

/// O brilho da ligação nova (shader Metal `muralConnectorGlint`): qual ligação foi criada agora e quando o brilho começa e termina.
/// É o estado do efeito; a view (`ConnectorGlintLayer`) só o desenha. Um brilho novo substitui o anterior. Quem decide se vale tocar
/// (nível dos efeitos, Reduzir Movimento) é quem chama; desfazer e refazer não brilham (a ligação volta quieta).
@MainActor
@Observable
final class ConnectorGlint {
    nonisolated struct Glint: Equatable, Sendable {
        /// Distingue dois brilhos seguidos: cada um toca de novo.
        let serial: Int
        let connectorID: UUID
        /// Quando começou, no relógio monótono (`ProcessInfo.systemUptime`).
        let startedAt: TimeInterval

        /// Se ainda vale tocar agora. Um brilho que ninguém desenhou até o fim (aba em segundo plano, tela ocupada) não aparece tarde.
        func isActive(at now: TimeInterval) -> Bool {
            now - startedAt < ConnectorGlint.duration + ConnectorGlint.slack
        }
    }

    /// Quanto dura o brilho, em segundos.
    nonisolated static let duration: Double = 0.5
    /// Quanto depois do fim o brilho ainda vale tocar.
    nonisolated static let slack: TimeInterval = 0.3

    private(set) var current: Glint?

    @ObservationIgnored private var serial = 0
    @ObservationIgnored private var expiry: Task<Void, Never>?

    /// Começa o brilho na ligação `connectorID`, no lugar do que tocava.
    func start(_ connectorID: UUID, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        expiry?.cancel()
        serial &+= 1
        let glint = Glint(serial: serial, connectorID: connectorID, startedAt: now)
        current = glint
        // O brilho termina sozinho um pouco depois do fim da animação; um brilho novo cancela esta espera.
        expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(Self.duration + 0.1)) } catch { return }
            guard !Task.isCancelled else { return }
            self?.finish(glint.serial)
        }
    }

    /// Encerra o brilho `serial`; um mais novo não é tocado.
    func finish(_ serial: Int) {
        if current?.serial == serial { current = nil }
    }
}

/// A camada do brilho: UMA, no mural, sobre as ligações e sob os cartões, do tamanho da caixa da ligação que brilha (mais uma folga
/// para o halo), com um filtro Metal ligado só enquanto o brilho toca. Só existe na árvore enquanto há brilho no modelo; não recebe
/// cliques e não existe para a acessibilidade.
struct ConnectorGlintLayer: View {
    let glint: ConnectorGlint?
    let lines: [ConnectorGeometry.Line]

    var body: some View {
        if glint?.current != nil { ConnectorGlintStroke(glint: glint, lines: lines) }
    }
}

/// O desenho do brilho, montado só enquanto toca. Montado, o brilho do modelo chega pelo `onChange(initial:)` e põe a contagem em 1.
///
/// O animador só toca quando o gatilho muda e termina parado no valor final (0): por isso o gatilho é uma contagem desta view, que
/// sobe a cada brilho novo. A ligação tocada é guardada à parte, para o brilho poder terminar no modelo sem tirá-la do meio da
/// animação. Se a ligação sair da tela, ou for apagada durante o brilho, a camada fica sem linha e nada é desenhado.
private struct ConnectorGlintStroke: View {
    let glint: ConnectorGlint?
    let lines: [ConnectorGeometry.Line]

    @State private var plays = 0
    @State private var playing: ConnectorGlint.Glint?

    /// A folga em volta da caixa da linha, em pontos do mural: o halo do brilho e a ponta de seta.
    private static let padding: CGFloat = 24

    var body: some View {
        let line = playing.flatMap { played in lines.first { $0.id == played.connectorID } }
        let box = line?.segment.bounds.insetBy(dx: -Self.padding, dy: -Self.padding) ?? .zero
        let start = CGPoint(x: (line?.segment.start.x ?? 0) - box.minX, y: (line?.segment.start.y ?? 0) - box.minY)
        let end = CGPoint(x: (line?.segment.end.x ?? 0) - box.minX, y: (line?.segment.end.y ?? 0) - box.minY)
        let tail = Float(min(box.width + box.height, 360) * 0.25)
        Rectangle()
            .fill(.black)
            .frame(width: box.width, height: box.height)
            .keyframeAnimator(initialValue: 0.0, trigger: plays) { content, progress in
                content
                    .colorEffect(
                        ShaderLibrary.default.muralConnectorGlint(
                            .float2(Float(start.x), Float(start.y)), .float2(Float(end.x), Float(end.y)),
                            .float(Float(progress)), .float(tail), .color(.accentColor)),
                        isEnabled: line != nil && progress > 0 && progress < 1
                    )
                    .opacity(line != nil && progress > 0 && progress < 1 ? 1 : 0)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    LinearKeyframe(1.0, duration: ConnectorGlint.duration)
                }
            }
            .offset(x: box.minX, y: box.minY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: glint?.current, initial: true) { _, new in
                guard let new, new.serial != playing?.serial, new.isActive(at: ProcessInfo.processInfo.systemUptime) else { return }
                playing = new
                plays &+= 1
            }
    }
}
