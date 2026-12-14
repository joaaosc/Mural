import SwiftUI

/// Faixa de abas como a do Safari no layout compacto: uma aba por mural aberto, todas da mesma
/// largura, na mesma linha dos botões da janela. Com abas demais para a largura, a faixa rola.
///
/// A largura é a que a barra der ao item (`WindowToolbar`, item elástico): a faixa só lê quanto recebeu e divide entre as abas.
struct BoardTabStrip: View {
    let tabs: MuralTabs

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visibleTabID: UUID?
    /// Quanto a barra deu à faixa, medido pelo próprio layout (não é palpite: muda junto com a janela e a barra lateral).
    @State private var width: CGFloat = 0

    static let spacing: CGFloat = 4
    static let minimumTabWidth: CGFloat = 90
    static let height: CGFloat = 30
    /// Margem entre as abas e a borda do vidro que as envolve.
    static let glassInset: CGFloat = 3
    /// Altura do item na barra: a aba mais a margem do vidro.
    static let itemHeight: CGFloat = height + glassInset * 2
    /// Menor largura do item: uma aba legível. Abaixo disso o sistema manda outros itens ao menu de transbordo primeiro.
    static let minimumWidth: CGFloat = minimumTabWidth + glassInset * 2
    /// Teto do item elástico: maior que qualquer tela, só para dizer à barra que ele cresce.
    static let maximumWidth: CGFloat = 10_000

    var body: some View {
        let count = tabs.tabs.count
        let inner = max(0, width - Self.glassInset * 2)
        let tabWidth = Self.tabWidth(count: count, available: inner)
        let fits = CGFloat(count) * tabWidth + Self.spacing * CGFloat(max(0, count - 1)) <= inner + 0.5
        ScrollView(.horizontal) {
            HStack(spacing: Self.spacing) {
                ForEach(tabs.tabs) { tab in
                    BoardTabButton(
                        title: tab.title,
                        isSelected: tab.id == tabs.selectedID,
                        canCloseOthers: count > 1,
                        onSelect: { tabs.select(tab.id) },
                        onClose: { tabs.close(tab.id) },
                        onCloseOthers: { tabs.closeOthers(tab.id) },
                        onRename: tabs.canRename(tab) ? { tabs.requestRename(tab) } : nil,
                        deleteTitle: BoardDeletionRequest.menuTitle(role: tabs.role(for: tab.session.cloud)),
                        onDelete: { Task { await tabs.requestDelete(tab.route, name: tab.title) } }
                    )
                    .frame(width: tabWidth, height: Self.height)
                    .id(tab.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollPosition(id: $visibleTabID, anchor: .leading)
        .scrollIndicators(.never)
        .scrollDisabled(fits)
        .frame(height: Self.height)
        .clipShape(.capsule)
        .padding(Self.glassInset)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            width = $0
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("board-tab-strip")
        .onChange(of: tabs.selectedID, initial: true) { _, selectedID in
            reveal(selectedID)
        }
        .onChange(of: width) { _, _ in
            reveal(tabs.selectedID)
        }
    }

    /// Largura de cada aba: a faixa dividida igualmente, sem passar do mínimo legível.
    static func tabWidth(count: Int, available: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        let shared = (available - spacing * CGFloat(count - 1)) / CGFloat(count)
        return max(minimumTabWidth, shared.rounded(.down))
    }

    private func reveal(_ id: UUID?) {
        guard let id else { return }
        if reduceMotion {
            visibleTabID = id
        } else {
            withAnimation(.easeInOut(duration: 0.18)) { visibleTabID = id }
        }
    }
}

/// Uma aba: o nome do mural no meio e, ao passar o ponteiro, o "×" à esquerda, como no Safari.
struct BoardTabButton: View {
    let title: String
    let isSelected: Bool
    var canCloseOthers = true
    var onSelect: () -> Void
    var onClose: () -> Void
    var onCloseOthers: () -> Void = {}
    /// "Renomear…"; `nil` esconde o item (rascunho de exemplo, mural só para leitura).
    var onRename: (() -> Void)?
    /// O rótulo do item que exclui o mural: o de quem recebeu o convite é "Sair do Mural Compartilhado…".
    var deleteTitle = String(localized: "Apagar Mural…", comment: "Ação de menu para apagar um mural")
    var onDelete: () -> Void = {}

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onSelect) {
            label
                // A animação vale só para o preenchimento sair de uma aba e surgir na outra; a largura das abas não é animada.
                // Sem animação com Reduzir Movimento: o preenchimento troca de aba na hora.
                .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: isSelected)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background { hoverBackground }
        .overlay(alignment: .leading) {
            if isHovering {
                Button("Fechar aba \(title)", systemImage: "xmark", action: onClose)
                    .labelStyle(.iconOnly)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    // O símbolo fica onde estava (centro a 15 pt da borda); só a área de clique cresceu.
                    .padding(.leading, 3)
                    .help("Fechar aba (⌘W)")
            }
        }
        .onHover { isHovering = $0 }
        .contextMenu {
            if let onRename {
                Button("Renomear…", action: onRename)
                    .accessibilityIdentifier("board-tab-rename")
                Divider()
            }
            Button("Fechar aba", action: onClose)
            Button("Fechar outras abas", action: onCloseOthers)
                .disabled(!canCloseOthers)
            Divider()
            Button(deleteTitle, role: .destructive, action: onDelete)
        }
        .help(title)
        .accessibilityIdentifier("board-tab")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction(named: "Fechar aba", onClose)
    }

    /// O rótulo da aba. A faixa inteira já é uma cápsula de vidro do sistema (o item da barra da janela); a aba selecionada vai
    /// marcada por PREENCHIMENTO translúcido, e não por vidro próprio: vidro sobre vidro (a cápsula do sistema por baixo e outra
    /// por cima) desenhava contorno duplo e deixava o título menos nítido. O preenchimento vai atrás do texto no próprio rótulo,
    /// com o mesmo ramo para todas as abas (`.clear` nas outras), para a view não ser recriada ao trocar de aba. O botão
    /// (`board-tab`, rótulo, traço de selecionado) envolve o rótulo, então o elemento de acessibilidade continua por fora.
    private var label: some View {
        Text(title)
            .font(.callout.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .lineLimit(1)
            // Cortar no fim ("Rascu…"): no meio, na aba mais estreita, sobrava "R…plo", que não diz nada.
            .truncationMode(.tail)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(isSelected ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .capsule)
    }

    /// O ponteiro numa aba que não está selecionada dá um preenchimento leve.
    @ViewBuilder
    private var hoverBackground: some View {
        if isHovering, !isSelected { Capsule().fill(.fill.quaternary) }
    }
}

#if DEBUG
#Preview("Abas", traits: .fixedLayout(width: 900, height: 80)) {
    HStack(spacing: 4) {
        BoardTabButton(title: "Rascunho de exemplo", isSelected: true, onSelect: {}, onClose: {})
        BoardTabButton(title: "Viagem ao Japão", isSelected: false, onSelect: {}, onClose: {})
        BoardTabButton(title: "Obra da casa nova com um nome bem comprido", isSelected: false, onSelect: {}, onClose: {})
    }
    .frame(height: BoardTabStrip.height)
    .padding(24)
    .background { PreviewBackdrop() }
}
#endif
