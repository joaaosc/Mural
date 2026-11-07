import SwiftUI

/// Desfoque suave dos cartões que passam sob a barra da janela, no lugar do efeito de borda do sistema: uma faixa de material no
/// alto do mural, opaca atrás da barra e esmaecendo até sumir logo abaixo dela.
///
/// O efeito nativo (`scrollEdgeEffectStyle`) não aparece aqui, mesmo com o `ScrollView` do mural recebendo a barra como área segura
/// (medido em 07/11: nenhum pixel muda em quatro configurações): o sistema só o desenha sob barras que o SwiftUI administra, e a
/// barra do Mural é uma `NSToolbar` montada à mão. A faixa fica POR CIMA do mural, sem mexer na geometria nem no clique, e os
/// filtros flutuantes ficam por cima dela.
///
/// Mora no fundo do mural (`backgroundCanvas` do `RootView`, como o minimapa), e não por cima de tudo: uma página aberta (pasta,
/// foto, PDF, nota) cobre o mural e fica sem faixa. Com Reduzir Transparência a faixa tem a cor do mural, e sobre uma página de
/// outra cor viraria uma tarja.
struct ToolbarEdgeEffect: View {
    /// Altura da barra da janela sobre o mural (`toolbarInset`); 0 (sem barra sobre o mural) não desenha nada.
    let inset: CGFloat

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Quanto o esmaecimento desce abaixo da barra.
    private static let fade: CGFloat = 16

    var body: some View {
        if inset > 0 {
            let height = inset + Self.fade
            strip
                .frame(height: height)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0),
                            .init(color: .black, location: inset / height),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom)
                }
                // O mural fica na área segura, abaixo da barra: a faixa sobe até a borda da janela, sob ela. Presa ao alto de um quadro
                // que ocupa a altura toda, para o `ignoresSafeArea` não esticar a própria faixa.
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Com Reduzir Transparência, a cor sólida do mural em vez do material.
    @ViewBuilder
    private var strip: some View {
        if reduceTransparency {
            Theme.canvas
        } else {
            Rectangle().fill(.ultraThinMaterial)
        }
    }
}
