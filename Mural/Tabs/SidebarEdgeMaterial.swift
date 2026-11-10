import SwiftUI

/// O material por baixo dos blocos fixos da lista de murais (o do alto, com a barra da janela, o seletor e a busca, e o do rodapé):
/// as linhas rolam por baixo deles, e sem fundo o texto delas se misturava ao do seletor, da busca e da contagem.
///
/// Vai como fundo do conteúdo de cada `safeAreaBar`, então a altura acompanha o bloco sem medir nada. Sobe (ou desce) até a borda da
/// janela, por baixo da barra e dos semáforos, fica CHEIO por trás de todo o bloco e esmaece nos 12 pt seguintes, já por cima das
/// linhas (o fundo se estende 12 pt para o lado delas), para não deixar degrau. Com "Reduzir transparência" o próprio sistema deixa
/// o material opaco: não há ramo para isso aqui.
///
/// Por que material próprio: medido em 09/11, o efeito de borda do sistema (`scrollEdgeEffectStyle`, `safeAreaBar`) não aparece neste
/// macOS nem numa janela SwiftUI comum com `.toolbar`, com a janela ativa ou não, e as linhas da lista passavam nítidas por baixo do
/// seletor, da busca e do rodapé. O mural, por isso, também fica sem faixa sob a barra.
struct SidebarEdgeMaterial: View {
    /// A borda da janela de onde o material parte: `.top` para o bloco do alto, `.bottom` para o rodapé.
    let edge: VerticalEdge

    /// Quanto o esmaecimento ocupa, além do bloco, do lado das linhas.
    private static let fade: CGFloat = 12

    var body: some View {
        Rectangle()
            .fill(.regularMaterial)
            .mask { mask }
            // Recuo negativo: o fundo passa `fade` do fim do bloco, e o degradê da máscara cai nessa sobra, fora do bloco.
            .padding(edge == .top ? .bottom : .top, -Self.fade)
            .ignoresSafeArea(edges: edge == .top ? .top : .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Cheia da borda da janela até `fade` antes do fim do fundo e esmaecendo nos `fade` finais (a sobra fora do bloco).
    private var mask: some View {
        let fade = LinearGradient(
            colors: [.black, .clear], startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top
        )
        .frame(height: Self.fade)
        return VStack(spacing: 0) {
            if edge == .top {
                Rectangle().fill(.black)
                fade
            } else {
                fade
                Rectangle().fill(.black)
            }
        }
    }
}
