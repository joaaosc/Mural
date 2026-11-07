import SwiftUI

/// Desfoque suave do que passa sob a barra da janela, no lugar do efeito de borda do sistema: uma faixa de material no alto, opaca
/// atrás da barra e esmaecendo até sumir logo abaixo dela.
///
/// O efeito nativo (`scrollEdgeEffectStyle`) não aparece aqui, mesmo com o `ScrollView` do mural recebendo a barra como área segura
/// (medido em 07/11: nenhum pixel muda em quatro configurações): o sistema só o desenha sob barras que o SwiftUI administra, e a
/// barra do Mural é uma `NSToolbar` montada à mão. A faixa fica por cima do que rola, sem mexer na geometria nem no clique.
///
/// São duas, da mesma altura e com a mesma máscara, para a faixa seguir sem corte da lista para o mural: uma no fundo do mural
/// (`backgroundCanvas` do `RootView`, por baixo dos filtros flutuantes; uma página aberta cobre o mural e fica sem faixa) e outra sobre
/// as linhas da lista de murais (`MuralsSidebar`), por baixo do seletor e do campo de busca.
struct ToolbarEdgeEffect: View {
    /// Altura da barra da janela por cima desta view (medida por quem a usa); 0 (sem barra) não desenha nada.
    let inset: CGFloat
    /// Com Reduzir Transparência, a cor sólida no lugar do material; `nil` não desenha nada (sobre a lista, que o sistema já deixa
    /// opaca: a cor do mural ali viraria uma tarja).
    var reducedTransparencyColor: Color?

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Quanto o esmaecimento desce abaixo da barra.
    private static let fade: CGFloat = 16

    var body: some View {
        if inset > 0, let fill {
            let height = inset + Self.fade
            Rectangle()
                .fill(fill)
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
                // A view fica na área segura, abaixo da barra: a faixa sobe até a borda da janela, sob ela. Presa ao alto de um quadro
                // que ocupa a altura toda, para o `ignoresSafeArea` não esticar a própria faixa.
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var fill: AnyShapeStyle? {
        guard reduceTransparency else { return AnyShapeStyle(.ultraThinMaterial) }
        return reducedTransparencyColor.map { AnyShapeStyle($0) }
    }
}
