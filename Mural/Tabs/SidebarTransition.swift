import MuralKit
import SwiftUI
import os

/// Acompanha a animação da barra lateral da janela: o marco "Alternar barra lateral" do Instruments vai do instante em que a
/// barra muda até o fim da animação.
///
/// Fica entre o conteúdo e o `.animation(value: showsSidebar)` da janela. A animação interpola `progress` quadro a quadro, e é o
/// valor no meio do caminho que diz que ela está em curso: não há contador nem temporizador que possa ficar preso. Com "reduzir
/// movimento" (sem animação) o valor já chega pronto, e o marco abre e fecha na hora.
struct SidebarTransition: ViewModifier, Animatable {
    let isShown: Bool
    /// 0 com a barra escondida, 1 à mostra.
    var progress: Double
    @State private var signpost: OSSignpostIntervalState?

    /// Quanto falta para o destino quando a animação conta como terminada: 1 % dos 240 pt da barra são 2,4 pt, que ninguém vê.
    /// A cauda da mola leva mais 100 ms até zerar de verdade, e esperar por ela só alongaria o marco.
    private static let settledMargin = 0.01

    init(isShown: Bool) {
        self.isShown = isShown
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
        content
            .onChange(of: isShown) { _, shown in
                // Trocar de novo no meio da animação fecha o marco anterior e abre outro.
                endSignpost()
                signpost = MuralSignposts.interaction.beginInterval("Alternar barra lateral")
                if progress == (shown ? 1 : 0) { endSignpost() }
            }
            .onChange(of: isTransitioning) { _, transitioning in
                if !transitioning { endSignpost() }
            }
    }

    private func endSignpost() {
        guard let signpost else { return }
        MuralSignposts.interaction.endInterval("Alternar barra lateral", signpost)
        self.signpost = nil
    }
}
