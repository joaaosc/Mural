import AppKit
import SwiftUI

/// A troca de tema que se espalha pela janela a partir do ponto clicado: o pedido (feito por quem troca o tema, ANTES de trocar), a onda
/// que nasce quando a paleta em uso muda de fato e quando ela termina. É o estado do efeito; a view (`ThemeSpreadOverlay`) só o
/// desenha. Uma troca nova substitui a anterior.
///
/// O pedido é separado da onda de propósito: a paleta em uso também muda sozinha (passar para o mural de outra aba, que tem tema
/// próprio) e isso não é uma escolha da pessoa, então não deve ter onda. Só uma troca que alguém pediu, e que de fato mudou a paleta em
/// uso logo depois, vira onda.
@MainActor
final class ThemeSpread {
    static let shared = ThemeSpread()

    /// Uma onda em curso.
    struct Wave: Equatable {
        /// Distingue duas ondas seguidas: cada uma toca de novo.
        let serial: Int
        /// Onde a pessoa clicou, em coordenadas de TELA (`NSEvent.mouseLocation`); `nil` vale o centro da janela.
        let screenPoint: CGPoint?
        /// A paleta que valia antes da troca: o véu da onda tem o tom do mural dela.
        let previous: ThemePalette
        /// Quando começou, no relógio monótono (`ProcessInfo.systemUptime`).
        let startedAt: TimeInterval

        /// Se ainda vale tocar em `now`. Uma onda que ninguém desenhou até o fim (janela em segundo plano) não aparece tarde.
        func isActive(at now: TimeInterval) -> Bool {
            now - startedAt < ThemeSpread.duration + ThemeSpread.slack
        }
    }

    /// A onda toda, em segundos (abaixo do teto de 0,5 s dos efeitos transitórios, com a cauda do véu).
    nonisolated static let duration: TimeInterval = 0.5
    /// Quanto depois do fim a onda ainda vale tocar, para uma pausa de alguns quadros da tela ocupada não a perder.
    nonisolated static let slack: TimeInterval = 0.3
    /// Quanto tempo um pedido espera a paleta mudar. A troca vem logo depois do clique; passado isto o pedido é de outra coisa.
    nonisolated static let requestLifetime: TimeInterval = 0.6

    private struct Request {
        let screenPoint: CGPoint?
        let previous: ThemePalette
        let requestedAt: TimeInterval
    }

    private var pending: Request?
    private var serial = 0

    /// Avisa que a pessoa vai trocar o tema: `screenPoint` é o ponteiro (em coordenadas de tela) e `previous`, a paleta em uso agora.
    /// Chamado ANTES de mudar a paleta; o pedido de antes é descartado.
    func request(
        from screenPoint: CGPoint?, previous: ThemePalette, now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        pending = Request(screenPoint: screenPoint, previous: previous, requestedAt: now)
    }

    /// A paleta em uso mudou: se há um pedido fresco, vira a onda (e o pedido é gasto); senão, nada. Sem pedido de Reduzir Movimento ou
    /// do nível "Desligados": quem desenha pergunta antes (`TransientEffects`) e, nesse caso, não chama, e o pedido expira sozinho.
    func consume(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Wave? {
        defer { pending = nil }
        guard let pending, now - pending.requestedAt <= Self.requestLifetime else { return nil }
        serial &+= 1
        return Wave(serial: serial, screenPoint: pending.screenPoint, previous: pending.previous, startedAt: now)
    }

    /// O ponto da onda em pontos da área da janela (origem no canto de cima, à esquerda), a partir do ponteiro em coordenadas de tela.
    /// `nil` quando o ponteiro está fora da janela (a troca veio dos Ajustes, outra janela): a onda sai do centro.
    nonisolated static func localPoint(screenPoint: CGPoint?, windowFrame: CGRect) -> CGPoint? {
        guard let screenPoint, windowFrame.contains(screenPoint) else { return nil }
        // A tela tem a origem embaixo; a camada, em cima.
        return CGPoint(x: screenPoint.x - windowFrame.minX, y: windowFrame.maxY - screenPoint.y)
    }
}

/// O véu da troca de tema: UMA camada por cima da janela, com um filtro Metal (`muralThemeSpread`) que só existe na árvore enquanto a
/// onda toca (`TransientLayer`: sem cliques e fora da acessibilidade). O tema novo já vale por baixo; o véu desenha o tom do mural
/// anterior recuando em círculo a partir do ponto clicado.
///
/// A onda nasce quando a paleta em uso muda (transição no modelo), e só se alguém a pediu antes (`ThemeSpread.request`).
private struct ThemeSpreadEffect: ViewModifier {
    let tabs: MuralTabs

    private let effects = TransientEffects()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var plays = 0
    @State private var previous: ThemePalette = .neutral
    /// O ponto da onda em pontos da janela; `nil` vale o centro (resolvido na hora de desenhar, com o tamanho da camada).
    @State private var origin: CGPoint?

    /// O quanto o véu do tom antigo cobre no começo: os cartões continuam à vista por baixo.
    nonisolated private static let strength: Float = 0.55

    func body(content: Content) -> some View {
        let appearance = PaletteAppearance(colorScheme: colorScheme, contrast: contrast)
        let previousCanvas = Theme.canvas(for: appearance, in: previous)
        let isDark: Float = colorScheme == .dark ? 1 : 0
        content
            .onChange(of: ThemeStore.shared.palette) { _, _ in
                guard effects.isAllowed, let wave = ThemeSpread.shared.consume(),
                    wave.isActive(at: ProcessInfo.processInfo.systemUptime)
                else { return }
                previous = wave.previous
                origin = tabs.window.flatMap { ThemeSpread.localPoint(screenPoint: wave.screenPoint, windowFrame: $0.frame) }
                plays &+= 1
            }
            .transientLayer(
                trigger: plays, duration: ThemeSpread.duration, isAllowed: effects.isAllowed, ignoresSafeArea: true
            ) { [origin, previousCanvas, isDark] time in
                let progress = Float(time / ThemeSpread.duration)
                Rectangle()
                    .fill(.black)
                    .visualEffect { view, proxy in
                        view.colorEffect(
                            ShaderLibrary.default.muralThemeSpread(
                                .float2(proxy.size), .float2(origin ?? CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)),
                                .float(progress), .float(Self.strength), .float(isDark), .color(previousCanvas)))
                    }
            }
    }
}

extension View {
    /// A onda da troca de tema por cima desta view (a raiz da janela do Mural): nada na árvore enquanto não há troca.
    func themeSpread(tabs: MuralTabs) -> some View {
        modifier(ThemeSpreadEffect(tabs: tabs))
    }
}
