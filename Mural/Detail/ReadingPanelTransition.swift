import SwiftUI

/// Acompanha a animação do painel de leitura e a conta como "a barra lateral está animando" (`isSidebarTransitioning`): a página
/// de PDF muda de largura a cada quadro enquanto o painel entra ou sai, e o `ReadingLayoutReader` congela a medida até o fim, como
/// faz com a lista de murais (`SidebarTransition`).
///
/// Fica entre o conteúdo e o `.animation(value:)` do painel. A animação interpola `progress` quadro a quadro, e é o valor no meio
/// do caminho que diz que ela está em curso: não há contador nem temporizador que possa ficar preso. Com "Reduzir movimento"
/// (sem animação) o valor já chega pronto e o sinal nunca liga.
struct ReadingPanelTransition: ViewModifier, Animatable {
    /// 0 com o painel fechado, 1 aberto.
    var progress: Double
    /// O sinal que já vem de fora (a lista de murais); o painel só acrescenta o dele.
    @Environment(\.isSidebarTransitioning) private var inheritedTransition

    /// Quanto falta para o destino quando a animação conta como terminada: 1 % dos 280 pt são 2,8 pt, que ninguém vê.
    private static let settledMargin = 0.01

    init(isShown: Bool) {
        progress = isShown ? 1 : 0
    }

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private var isTransitioning: Bool {
        progress > Self.settledMargin && progress < 1 - Self.settledMargin
    }

    func body(content: Content) -> some View {
        content.environment(\.isSidebarTransitioning, inheritedTransition || isTransitioning)
    }
}
