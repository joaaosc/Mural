import SwiftUI

/// O material por baixo dos blocos fixos da lista de murais (o do alto, com a barra da janela, o seletor e a busca, e o do rodapé):
/// as linhas rolam por baixo deles, e sem fundo o texto delas se misturava ao do seletor, da busca e da contagem.
///
/// Vai como fundo do conteúdo de cada `safeAreaBar`, então a altura acompanha o bloco sem medir nada. Sobe (ou desce) até a borda da
/// janela, por baixo da barra e dos semáforos, e esmaece nos últimos 12 pt do lado das linhas, para não deixar degrau. Com "Reduzir
/// transparência" o próprio sistema deixa o material opaco: não há ramo para isso aqui.
struct SidebarEdgeMaterial: View {
    /// A borda da janela de onde o material parte: `.top` para o bloco do alto, `.bottom` para o rodapé.
    let edge: VerticalEdge

    /// Quanto o esmaecimento ocupa, do lado das linhas.
    private static let fade: CGFloat = 12

    var body: some View {
        Rectangle()
            .fill(.regularMaterial)
            .mask { mask }
            .ignoresSafeArea(edges: edge == .top ? .top : .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Opaca até perto das linhas e esmaecendo até elas: o degradê fica na ponta de dentro, a cor cheia na da borda.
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
