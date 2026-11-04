import MuralKit
import SwiftUI
import os

extension EnvironmentValues {
    /// A barra lateral está animando (entrando ou saindo). A largura do mural muda a cada quadro, e quem refaz um layout caro a
    /// cada passo dela (o texto da nota) congela a medida enquanto isto vale e aplica a última no fim (`ReadingLayoutHold`).
    @Entry var isSidebarTransitioning = false
}

/// Acompanha a animação da barra lateral da janela: publica `isSidebarTransitioning` pelo ambiente e leva o marco "Alternar barra
/// lateral" do Instruments do instante em que a barra muda até o fim da animação.
///
/// Fica entre o conteúdo e o `.animation(value: showsSidebar)` da janela. A animação interpola `progress` quadro a quadro, e é o
/// valor no meio do caminho que diz que ela está em curso: não há contador nem temporizador que possa ficar preso, e o sinal volta
/// a falso sozinho, mesmo se a pessoa alternar de novo no meio. Com "reduzir movimento" (sem animação) o valor já chega pronto: o
/// sinal nunca liga, e o marco abre e fecha na hora.
struct SidebarTransition: ViewModifier, Animatable {
    let isShown: Bool
    /// 0 com a barra escondida, 1 à mostra.
    var progress: Double
    /// Quem recebe o `progress` a cada quadro para a barra da janela acompanhar a borda da lista; nil em testes e prévias.
    let edge: SidebarEdgeLink?
    @State private var signpost: OSSignpostIntervalState?

    /// Quanto falta para o destino quando a animação conta como terminada: 1 % dos 240 pt da barra são 2,4 pt, que ninguém vê.
    /// A cauda da mola leva mais 100 ms até zerar de verdade, e esperar por ela só alongaria o marco.
    private static let settledMargin = 0.01

    init(isShown: Bool, edge: SidebarEdgeLink? = nil) {
        self.isShown = isShown
        self.edge = edge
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
            .environment(\.isSidebarTransitioning, isTransitioning)
            .onChange(of: progress, initial: true) { _, value in edge?.progress = value }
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
