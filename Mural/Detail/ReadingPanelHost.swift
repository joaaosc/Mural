import SwiftUI

/// A página de PDF com o painel de leitura à direita, espelhando a lista de murais: a página recua na largura do painel e o painel
/// fica por cima, de vidro. Num contêiner de verdade (`ZStack`), e não num `inspector` do sistema: o projeto saiu de um contêiner
/// dividido porque o mural perdia o teclado (`MuralWindowView.window`).
///
/// O `ReadingLayoutReader` de dentro mede a própria área, então a coluna do PDF se recentra sozinha na área que sobra; durante a
/// animação a medida fica congelada (`ReadingPanelTransition`).
struct ReadingPanelHost<Page: View>: View {
    let tools: ReadingTools
    /// Altura da barra da janela: o painel começa logo abaixo dela.
    let topInset: CGFloat
    @ViewBuilder var page: Page

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .trailing) {
            page
                .padding(.trailing, tools.isPanelOpen ? ReadingPanel.width : 0)
            if tools.isPanelOpen {
                ReadingPanel(tools: tools, topInset: topInset)
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing))
                    .zIndex(1)
            }
        }
        // Antes da animação, para ela interpolar o `progress` (ver `ReadingPanelTransition`).
        .modifier(ReadingPanelTransition(isShown: tools.isPanelOpen))
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: tools.isPanelOpen)
    }
}
