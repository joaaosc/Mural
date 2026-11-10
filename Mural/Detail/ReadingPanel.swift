import SwiftUI

/// O painel de leitura da página de PDF, à direita: vidro como o da lista de murais, com o que o documento oferece.
struct ReadingPanel: View {
    /// Largura do painel e recuo da página enquanto ele está aberto.
    static let width: CGFloat = 280

    let tools: ReadingTools
    /// Altura da barra da janela: o painel começa logo abaixo dela.
    let topInset: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ReadingOutlineList(tools: tools)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity)
        .background { SidebarGlass() }
        .padding(.top, topInset)
        // O elemento com rótulo e id fica por FORA do vidro (que é só o fundo), para chegar ao VoiceOver e ao XCUITest.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Painel de leitura")
        .accessibilityIdentifier("reading-panel")
    }
}
