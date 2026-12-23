import SwiftUI

/// O painel de leitura da página de PDF, de livro ou de nota, à direita: vidro como o da lista de murais, com o que o documento oferece.
struct ReadingPanel: View {
    /// Largura do painel e recuo da página enquanto ele está aberto. Comporta as três abas com símbolo e título nos cinco idiomas
    /// (incluindo "Surlignements" em francês e "Markierungen" em alemão) sem truncar.
    static let width: CGFloat = 336

    /// A pílula de zoom, com as margens de 12 pt dos dois lados, cabe à esquerda do painel aberto numa área de `contentWidth`.
    /// Numa janela estreita não cabe: ela fica no canto direito, por cima do painel, e o painel começa abaixo dela.
    static func fitsZoomPillBeside(pillWidth: CGFloat, contentWidth: CGFloat) -> Bool {
        contentWidth - width >= pillWidth + 24
    }

    let tools: ReadingTools
    /// Altura da barra da janela: o painel começa logo abaixo dela.
    let topInset: CGFloat

    var body: some View {
        // Um contêiner de verdade, e não um `Group`: o modificador de um `Group` valeria para cada filho, e a barra de cima seria
        // montada de novo a cada troca de aba.
        ZStack {
            switch tools.tab {
            case .outline:
                if tools.isBook {
                    ReadingBookOutlineList(tools: tools)
                } else if tools.isNote {
                    ReadingNoteOutlineList(tools: tools)
                } else {
                    ReadingOutlineList(tools: tools)
                }
            case .search: ReadingSearchView(tools: tools)
            case .highlights: ReadingHighlightsList(highlights: tools.highlights, hasDocument: tools.hasDocument)
            }
        }
        // O seletor de abas fica direto sobre o vidro, sem faixa nem divisor: as linhas rolam por baixo dele e se dissolvem
        // (`dissolvesUnderFixedBars`, nas rolagens de dentro). Preenchimento translúcido no botão selecionado: vidro sobre vidro
        // não é nativo.
        .safeAreaBar(edge: .top, spacing: 0) {
            HStack(spacing: 2) {
                ForEach(tools.availableTabs) { tab in
                    tabButton(tab)
                }
            }
            // Largura natural por aba (em vez de terços rígidos) com fonte `.callout`: evita truncar "Surlignements", "Markierungen"
            // e "Resaltados" quando a terceira aba é mais longa que as duas primeiras.
            .font(.callout)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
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
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background { if isSelected { SelectionHighlight(shape: .capsule, opacity: 0.12) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            isSelected
                ? String(
                    localized: "\(tab.title), selecionada", comment: "Fala da aba selecionada do painel de leitura; o valor é o nome da aba"
                )
                : tab.title
        )
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(tab.identifier)
    }
}
