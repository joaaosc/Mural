import SwiftUI

/// A camada de um efeito transitório de luz (a frente da lista, a onda do clique, a passada das telas, o véu do tema): ela só existe
/// na árvore ENQUANTO O EFEITO TOCA. Em repouso não há nada montado por cima do conteúdo, então a camada não pode tomar um clique nem
/// aparecer para a acessibilidade (o mural e as barras seguem clicáveis para o Controle por Voz e para os testes de interface).
///
/// O efeito começa na TRANSIÇÃO do gatilho no modelo (`trigger` muda), nunca quando a view aparece; um gatilho novo no meio recomeça do
/// zero. `layer` recebe o tempo decorrido, em segundos, a cada quadro (`TimelineView`) e desenha a forma da luz; a camada fica
/// invisível fora de `0 ..< duration`, então o quadro de folga antes de ela sair da árvore não pinta nada. A camada nunca recebe
/// cliques e não existe para o VoiceOver.
private struct TransientLayer<Trigger: Equatable, Layer: View>: ViewModifier {
    let trigger: Trigger
    let duration: Double
    /// O que `TransientEffects.isAllowed` respondeu: nível de efeitos e "Reduzir movimento".
    let isAllowed: Bool
    /// Se a camada vai até as bordas da janela, por baixo da barra de título e da lista (a luz da lista e o véu do tema).
    let ignoresSafeArea: Bool
    let layer: (Double) -> Layer

    @State private var runs = 0
    @State private var startedAt = Date.now
    @State private var isLive = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if isLive {
                    TimelineView(.animation) { context in
                        let time = max(context.date.timeIntervalSince(startedAt), 0)
                        layer(time).opacity(TransientLayerPhase.isVisible(at: time, duration: duration) ? 1 : 0)
                    }
                    .id(runs)
                    .ignoresSafeArea(edges: ignoresSafeArea ? .all : [])
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .onChange(of: trigger) { _, _ in
                guard isAllowed else { return }
                startedAt = .now
                runs &+= 1
                isLive = true
            }
            // Sai da árvore logo depois do fim; outro gatilho no meio cancela esta espera e começa a sua.
            .task(id: runs) {
                guard runs > 0 else { return }
                try? await Task.sleep(for: .seconds(duration + TransientLayerPhase.tail))
                if !Task.isCancelled { isLive = false }
            }
    }
}

/// A conta de quando a camada de um efeito transitório se vê (a parte que não depende de tela, para testar sozinha).
nonisolated enum TransientLayerPhase {
    /// Folga depois do fim da luz até a camada sair da árvore, em segundos.
    static let tail: Double = 0.05

    /// Se a luz está no ar `time` segundos depois do começo: só dentro de `0 ..< duration`.
    static func isVisible(at time: Double, duration: Double) -> Bool {
        time > 0 && time < duration
    }
}

extension View {
    /// Põe por cima desta view a camada `layer` de um efeito transitório, só enquanto ele toca (ver `TransientLayer`).
    func transientLayer<Trigger: Equatable, Layer: View>(
        trigger: Trigger, duration: Double, isAllowed: Bool, ignoresSafeArea: Bool = false,
        @ViewBuilder layer: @escaping (_ time: Double) -> Layer
    ) -> some View {
        modifier(
            TransientLayer(
                trigger: trigger, duration: duration, isAllowed: isAllowed, ignoresSafeArea: ignoresSafeArea,
                layer: layer))
    }
}
