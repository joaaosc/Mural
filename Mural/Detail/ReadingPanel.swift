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
            HStack(spacing: 4) {
                ForEach(ReadingPanelTab.allCases) { tab in
                    tabButton(tab)
                }
            }
            .padding(8)
            Divider()
            switch tools.tab {
            case .outline: ReadingOutlineList(tools: tools)
            case .search: ReadingSearchView(tools: tools)
            }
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

    /// Aba como botão simples; o selecionado vai no RÓTULO, que é o que o XCUITest e o VoiceOver leem.
    private func tabButton(_ tab: ReadingPanelTab) -> some View {
        let isSelected = tools.tab == tab
        return Button {
            tools.tab = tab
        } label: {
            Label(tab.title, systemImage: tab.symbol)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(isSelected ? Color.primary.opacity(0.12) : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isSelected ? "\(tab.title), selecionada" : tab.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(tab.identifier)
    }
}
