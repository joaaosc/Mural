import MuralKit
import SwiftUI

/// Barra flutuante de navegação e filtros.
///
/// No mural, fica na horizontal só com ícones. Dentro de uma pasta ou de um item, vira
/// uma coluna à esquerda com legenda embaixo de cada ícone; o vidro se transforma de um
/// formato no outro e o botão Voltar nasce do mesmo vidro.
///
/// Voltar e o grupo de filtros são vidro estático por trás de botões sem borda, com a área de clique dentro do rótulo, para o
/// clique valer em todo o espaço visível. Nada aqui usa vidro interativo, nem o `.buttonStyle(.glass)`: nesta barra, que morfa
/// dentro de um `GlassEffectContainer`, ele deixava cliques sem resposta, com o vidro acendendo normalmente.
///
/// O primeiro clique vale mesmo com a janela sem foco (`allowsWindowActivationEvents`): quem volta de outra janela e clica em
/// Voltar não precisa clicar duas vezes.
struct FloatingToolbar: View {
    var level: NavigationLevel
    var onBack: () -> Void
    @Binding var filter: BoardFilter?
    @Binding var colorFilter: TagColor?
    /// Informa a largura atual do botão Voltar dentro de uma página (`.item`), para a fileira de etiquetas não encostar nele.
    var onBackButtonWidthChange: ((CGFloat) -> Void)? = nil

    @Namespace private var glass
    @State private var isHoveringBack = false
    @AppStorage(BoardFiltersPreference.storageKey) private var showsFilters = true
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    private var isRail: Bool { level != .board }
    /// Dentro de uma página (`.item`) o Voltar é uma cápsula de uma linha, da mesma altura da pílula de zoom que fica do outro lado
    /// da faixa; na pasta ele continua o botão da coluna, com a legenda embaixo do ícone.
    private var isCompactBack: Bool { level == .item }
    /// A altura da cápsula do Voltar e da pílula de zoom: as duas ocupam a mesma faixa no alto da página.
    static let compactControlHeight: CGFloat = 30
    private var filters: [BoardFilter] { BoardFilter.available(at: level) }
    private var showsGroup: Bool {
        BoardFiltersPreference.showsGroup(preference: showsFilters, filter: filter, colorFilter: colorFilter)
    }

    var body: some View {
        let layout = isRail ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        GlassEffectContainer(spacing: 10) {
            layout {
                if level != .board {
                    let compact = isCompactBack
                    backButton
                        .glassEffect(.regular, in: .rect(cornerRadius: compact ? 16 : 14))
                        .glassEffectID("back", in: glass)
                        .onGeometryChange(for: CGFloat.self) { proxy in
                            compact ? proxy.size.width : 0
                        } action: { width in
                            onBackButtonWidthChange?(width)
                        }
                        .onDisappear { onBackButtonWidthChange?(0) }
                }
                if showsGroup && !filters.isEmpty {
                    filterGroup
                        .glassEffect(.regular, in: .rect(cornerRadius: isRail ? 16 : 20))
                        .glassEffectID("filters", in: glass)
                }
            }
        }
        .allowsWindowActivationEvents()
    }

    /// As margens ficam dentro do rótulo: são parte da área de clique, e o botão inteiro responde, de borda a borda do vidro.
    private var backButton: some View {
        Button(action: onBack) {
            Label("Voltar", systemImage: "chevron.backward")
                .labelStyle(ToolbarLabelStyle(showsTitle: isRail, isInline: isCompactBack))
                .padding(.horizontal, 8)
                .padding(.vertical, isCompactBack ? 0 : 4)
                .background(
                    isHoveringBack ? AnyShapeStyle(.fill.quaternary) : AnyShapeStyle(.clear),
                    in: .rect(cornerRadius: isCompactBack ? 16 : 14)
                )
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
        .onHover { isHoveringBack = $0 }
        .accessibilityLabel("Voltar")
        .accessibilityIdentifier("floating-back-button")
        .keyboardShortcut("[", modifiers: .command)
        .help("Voltar (⌘[ ou Esc)")
    }

    private var filterGroup: some View {
        let layout = isRail ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(filters) { option in
                let isSelected = filter == option
                Button(option.title, systemImage: option.symbol) {
                    filter = isSelected ? nil : option
                }
                .labelStyle(ToolbarLabelStyle(showsTitle: isRail))
                .buttonStyle(.borderless)
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .symbolVariant(isSelected && differentiateWithoutColor ? .fill : .none)
                .background {
                    if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 10), tinted: true, opacity: 0.16) }
                }
                .help(isSelected ? String(localized: "Mostrar tudo", comment: "Ajuda para desativar o filtro") : option.highlightHelp)
                // Sem legenda (barra horizontal), o nome precisa vir explícito para a acessibilidade.
                .accessibilityLabel(option.title)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
            colorFilterMenu
        }
        // Na coluna, a mesma largura do botão Voltar (rótulo de 56 + margem do vidro).
        .padding(.horizontal, isRail ? 8 : 4)
        .padding(.vertical, 4)
    }
}

extension FloatingToolbar {
    /// O ícone do botão: o círculo, ou o símbolo da cor escolhida com "Diferenciar sem cor".
    fileprivate var colorFilterSymbol: String {
        guard let colorFilter else { return "circle.dashed" }
        return differentiateWithoutColor ? colorFilter.symbolName : "circle.fill"
    }

    /// Destaque por cor: as sete cores do menu dos cartões; a escolhida esmaece os cartões de outra cor.
    fileprivate var colorFilterMenu: some View {
        let help =
            colorFilter.map {
                String(
                    localized: "Destacando \($0.displayName.lowercased()) (clique para trocar)",
                    comment: "Ajuda do filtro de cor; valor é o nome localizado da cor")
            } ?? String(localized: "Destacar uma cor", comment: "Ajuda para abrir o filtro de cor")
        // O visual é um rótulo comum, igual ao dos vizinhos (ícone sobre a legenda); o `Menu` fica por cima, transparente, só para
        // abrir as opções: ele desenha o próprio rótulo (ícone ao lado do texto, maior e cinza) e ignora estilo de rótulo.
        return ToolbarStackedLabel(icon: Image(systemName: colorFilterSymbol), title: Text("Cor"), showsTitle: isRail)
            .foregroundStyle(colorFilter.map { AnyShapeStyle($0.color) } ?? AnyShapeStyle(.primary))
            .background {
                if colorFilter != nil { SelectionHighlight(shape: .rect(cornerRadius: 10), tinted: true, opacity: 0.16) }
            }
            .accessibilityHidden(true)
            .overlay {
                Menu {
                    Picker("Destacar a cor", selection: $colorFilter) {
                        ForEach(TagColor.allCases) { color in
                            Label(color.displayName, systemImage: differentiateWithoutColor ? color.symbolName : "circle.fill")
                                .tint(color.color)
                                .tag(Optional(color))
                        }
                    }
                    .pickerStyle(.palette)
                    if colorFilter != nil {
                        Button("Mostrar todas as cores") { colorFilter = nil }
                    }
                } label: {
                    Color.clear.contentShape(.rect)
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .help(help)
                .accessibilityLabel("Destacar a cor")
                .accessibilityValue(
                    colorFilter?.displayName ?? String(localized: "Todas", comment: "Valor acessível quando nenhuma cor está destacada")
                )
                .accessibilityIdentifier("color-filter")
            }
    }
}

#if DEBUG
#Preview("Mural, pasta e item", traits: .fixedLayout(width: 360, height: 360)) {
    @Previewable @State var filter: BoardFilter? = .notes
    @Previewable @State var colorFilter: TagColor? = .green
    HStack(alignment: .top, spacing: 30) {
        FloatingToolbar(level: .board, onBack: {}, filter: $filter, colorFilter: $colorFilter)
        FloatingToolbar(level: .folder, onBack: {}, filter: $filter, colorFilter: $colorFilter)
        FloatingToolbar(level: .item, onBack: {}, filter: $filter, colorFilter: $colorFilter)
    }
    .padding(30)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background { PreviewBackdrop() }
}
#endif
