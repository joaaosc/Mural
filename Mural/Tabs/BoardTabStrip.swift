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
    /// Une o vidro da aba selecionada ao das outras: ao trocar de aba o vidro escorrega de uma para a outra.
    @Namespace private var glassNamespace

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
            GlassEffectContainer(spacing: Self.spacing) {
                HStack(spacing: Self.spacing) {
                    ForEach(tabs.tabs) { tab in
                        BoardTabButton(
                            title: tab.title,
                            isSelected: tab.id == tabs.selectedID,
                            glassNamespace: glassNamespace,
                            tabID: tab.id,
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
                // Os alvos de rolagem são os filhos do contêiner de layout (as abas), não o contêiner de vidro.
                .scrollTargetLayout()
            }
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
    /// Do vidro compartilhado da faixa; sem ele (pré-visualização) a aba selecionada fica com o preenchimento plano.
    var glassNamespace: Namespace.ID?
    /// Identidade do vidro de cada aba não selecionada (a selecionada usa um id fixo, e é isso que faz o vidro deslizar).
    var tabID = UUID()
    var canCloseOthers = true
    var onSelect: () -> Void
    var onClose: () -> Void
    var onCloseOthers: () -> Void = {}
    /// "Renomear…"; `nil` esconde o item (rascunho de exemplo, mural só para leitura).
    var onRename: (() -> Void)?
    /// O rótulo do item que exclui o mural: o de quem recebeu o convite é "Sair do Mural Compartilhado…".
    var deleteTitle = "Excluir Mural…"
    var onDelete: () -> Void = {}

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onSelect) {
            glassLabel
                // A animação vale só para o vidro deslizar; a largura das abas não é animada.
                // Sem animação com Reduzir Movimento: o vidro troca de aba na hora.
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

    /// O rótulo com o vidro aplicado a ele mesmo: o vidro é desenhado ATRÁS do texto, que fica nítido. Num fundo separado,
    /// dentro do `GlassEffectContainer`, o vidro era composto por cima do texto e o borrava. A aba selecionada é uma cápsula
    /// de vidro, também quando é a única; as outras usam `.identity` (sem efeito), no mesmo ramo, para a view não ser recriada.
    /// O botão (`board-tab`, rótulo, traço de selecionado) envolve o vidro, então o elemento de acessibilidade fica por fora.
    /// Sem `.interactive()`: o clique é do botão.
    @ViewBuilder
    private var glassLabel: some View {
        let label = Text(title)
            .font(.callout.weight(isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? .primary : .secondary)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 26)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        if let glassNamespace {
            label
                .glassEffect(isSelected ? .regular : .identity, in: .capsule)
                .glassEffectID(isSelected ? "selected-tab" : tabID.uuidString, in: glassNamespace)
        } else {
            label.background(isSelected ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear), in: .capsule)
        }
    }

    /// O ponteiro numa aba que não está selecionada dá um preenchimento leve.
    @ViewBuilder
    private var hoverBackground: some View {
        if isHovering, !isSelected { Capsule().fill(.fill.quaternary) }
    }
}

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
