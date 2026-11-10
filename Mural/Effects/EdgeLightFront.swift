import SwiftUI

/// A conta do tempo e da posição da frente de luz (a parte que não depende de tela, para testar sozinha).
nonisolated enum EdgeLight {
    /// A luz toda: sobe em 50 ms, fica um pouco depois de a lista chegar à borda e se apaga até 0,42 s. Abaixo do teto de 0,5 s.
    static let duration: Double = 0.42
    /// Quando a luz chega ao máximo, em segundos.
    static let riseTime: Double = 0.05

    /// O x da borda da lista, em pontos da camada, com a lista `progress` (0 a 1) do caminho: a lista de murais fica à esquerda e anda
    /// da borda da janela até `extent`; o painel de leitura, à direita, anda da borda direita para dentro.
    static func edgeX(progress: Double, extent: CGFloat, width: CGFloat, side: HorizontalEdge) -> CGFloat {
        let clamped = CGFloat(min(max(progress, 0), 1))
        switch side {
        case .leading: return extent * clamped
        case .trailing: return width - extent * clamped
        }
    }

    /// A intensidade da luz `time` segundos depois de a lista mudar: sobe depressa (curva suave) e cai devagar até zero, sem degrau
    /// nas pontas. Fora de 0...`duration` é zero.
    static func amount(at time: Double) -> Double {
        guard time > 0, time < duration else { return 0 }
        if time < riseTime { return smooth(time / riseTime) }
        return 1 - smooth((time - riseTime) / (duration - riseTime))
    }

    /// Onde, de cima (0) a baixo (1), fica o ponto mais brilhante da borda. Entrando, a luz desce; saindo, sobe: sempre no sentido em
    /// que a lista anda, para a borda não parecer uma linha parada.
    static func sweep(at time: Double, entering: Bool) -> Double {
        let fraction = min(max(time / duration, 0), 1)
        return entering ? fraction : 1 - fraction
    }

    private static func smooth(_ value: Double) -> Double {
        let clamped = min(max(value, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }
}

/// A frente de luz que acompanha a borda de uma lista lateral (a de murais ou o painel de leitura) enquanto ela entra ou sai: um
/// vinco fino de luz com um halo e dois fios de cor de dispersão, e uma sombra de contato do lado do mural (shader Metal
/// `muralEdgeLight`).
///
/// O vidro da lista é do sistema e não passa por filtro: a luz é UMA camada por cima do conteúdo, que só existe na árvore enquanto
/// toca (`TransientLayer`), sem cliques e fora da acessibilidade. Ela não distorce o mural por baixo (a página de um PDF ou de uma nota é uma view do AppKit, que não desenha
/// sob um filtro); o "brilho de vidro" é só de luz e de sombra.
///
/// É `Animatable` no `progress` da lista, no mesmo estilo de `SidebarTransition`: o x da borda sai da animação de verdade, quadro a
/// quadro, e acompanha a lista mesmo se a pessoa alternar de novo no meio. O tempo da luz sai de um relógio de quadros que começa quando
/// `isShown` muda (a transição de estado no modelo, nunca a aparição da view).
///
/// Vai ANTES do `.animation(value:)` da lista, para a animação dela interpolar o `progress`.
struct EdgeLightFront: ViewModifier, Animatable {
    let isShown: Bool
    /// A largura da lista, em pontos: o caminho que a borda anda.
    let extent: CGFloat
    /// O lado da janela em que a lista fica.
    let side: HorizontalEdge
    /// Onde a lista começa, de cima: o painel de leitura nasce abaixo da barra da janela; a lista de murais vai até o alto.
    let topInset: CGFloat
    /// 0 com a lista escondida, 1 à mostra.
    var progress: Double

    init(isShown: Bool, extent: CGFloat, side: HorizontalEdge = .leading, topInset: CGFloat = 0) {
        self.isShown = isShown
        self.extent = extent
        self.side = side
        self.topInset = topInset
        progress = isShown ? 1 : 0
    }

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    private let effects = TransientEffects()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        // A luz sai da cor do mural no tema, já resolvida para a aparência (uma cor fixa, como no foco de luz da busca).
        let canvas = Theme.canvas(for: PaletteAppearance(colorScheme: colorScheme, contrast: contrast))
        content.transientLayer(
            trigger: isShown, duration: EdgeLight.duration, isAllowed: effects.isAllowed, ignoresSafeArea: true
        ) { [progress, extent, side, topInset, isShown] time in
            let amount = Float(EdgeLight.amount(at: time))
            let sweep = Float(EdgeLight.sweep(at: time, entering: isShown))
            Rectangle()
                .fill(.black)
                .visualEffect { view, proxy in
                    view.colorEffect(
                        ShaderLibrary.default.muralEdgeLight(
                            .float2(proxy.size),
                            .float(Float(EdgeLight.edgeX(progress: progress, extent: extent, width: proxy.size.width, side: side))),
                            .float(side == .leading ? 1 : -1), .float(Float(topInset)), .float(amount), .float(sweep), .color(canvas))
                    )
                }
        }
    }
}
