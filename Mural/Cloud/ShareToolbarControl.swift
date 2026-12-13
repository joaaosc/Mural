#if DEBUG
import CloudKit
import MuralKit
import MuralSync
import SwiftUI

/// O botão Compartilhar da barra da janela, no lugar do antigo ícone do iCloud: abre o popover com o estado da sincronização, quem
/// tem acesso e as ações do papel da pessoa no mural. Divide a cápsula com informações, exportar e ajuda (`WindowToolbar`), por isso
/// tem o mesmo estilo dos vizinhos: sem borda própria, o vidro é o da barra.
struct ShareToolbarControl: View {
    let tab: BoardTab
    let tabs: MuralTabs
    let sync: CloudSyncController
    @Binding var isPresented: Bool

    var body: some View {
        let display = ShareDisplay(tab: tab, sync: sync)
        // O papel e o estado vêm do manifesto, que só se conhece depois de o mural carregar.
        let isLoaded = tab.session.model != nil
        Button {
            isPresented.toggle()
        } label: {
            ShareButtonLabel(symbolName: display.buttonSymbolName, hasWarning: isLoaded && display.status.isWarning)
        }
        // Hospedado na barra da janela (AppKit), como o zoom e o exportar: sem borda própria, o vidro é o da barra. Sem alvo, o item
        // escondido hospeda um botão igual a este (`ICloudShareToolbarContent`): estilo e `fixedSize` mudam nos dois lugares.
        .buttonStyle(.borderless)
        .fixedSize()
        .disabled(!isLoaded || !tabs.hasVisibleBoard)
        .help("Compartilhar")
        .accessibilityLabel(
            isLoaded
                ? display.accessibilityLabel
                : String(
                    localized: "Compartilhar \(tab.title)",
                    comment: "Rótulo de acessibilidade do botão Compartilhar enquanto o mural carrega: o valor é o título da aba")
        )
        .accessibilityIdentifier("share-button")
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            SharePopoverHost(tab: tab, tabs: tabs, sync: sync, dismiss: { isPresented = false })
        }
    }
}

extension ShareDisplay {
    /// O que o botão e o popover mostram do mural da aba, lido agora do manifesto e do controlador.
    @MainActor
    init(tab: BoardTab, sync: CloudSyncController) {
        let id = tab.boardID
        self.init(
            boardName: tab.title, cloud: tab.session.cloud, share: sync.shareStates[id], issue: sync.issues[id],
            isSending: sync.sendingBoards.contains(id), accountAvailable: sync.accountAvailable)
    }
}

/// O popover ligado ao controlador. Lê o estado de dentro do próprio corpo, para acompanhar as mudanças com ele aberto.
private struct SharePopoverHost: View {
    let tab: BoardTab
    let tabs: MuralTabs
    let sync: CloudSyncController
    let dismiss: () -> Void

    /// O convite que o iCloud já tem do mural, lido ao abrir o popover: com ele o botão passa a "Gerenciar pessoas…". Relido a cada
    /// abertura, para o sistema receber o convite com a versão atual do servidor.
    @State private var existingShare: CKShare?

    var body: some View {
        SharePopover(
            display: ShareDisplay(tab: tab, sync: sync),
            onRemoveFromICloud: { confirm { await tabs.requestRemoveFromICloud(tab.route, name: tab.title) } },
            // Para quem recebeu o convite, o pedido de exclusão já vira "sair do mural".
            onLeave: { confirm { await tabs.requestDelete(tab.route, name: tab.title) } },
            shareItem: shareItem
        )
        .task { await loadExistingShare() }
    }

    /// O item do botão Convidar: só com o iCloud de verdade e num mural salvo (o rascunho de exemplo ainda não é da pessoa).
    private var shareItem: BoardShareItem? {
        guard let service = sync.shareService, case .saved(let id) = tab.route else { return nil }
        return service.item(for: id, share: existingShare)
    }

    /// Só o mural da própria pessoa no iCloud pode já ter convite; num mural só deste Mac a zona nem existe. Uma falha (sem rede, por
    /// exemplo) deixa o botão "Convidar pessoas…", que busca o convite de novo na hora de convidar.
    private func loadExistingShare() async {
        guard let service = sync.shareService, case .saved(let id) = tab.route, tab.session.cloud?.database == .private else { return }
        existingShare = try? await service.existingShare(for: id)
    }

    /// Fecha o popover e pede a confirmação à janela, para o diálogo aparecer sem o popover na frente.
    private func confirm(_ request: @escaping @MainActor () async -> Void) {
        dismiss()
        Task { await request() }
    }
}

/// O ícone do botão: o símbolo do estado e, quando há um problema, um selo laranja no canto. O tamanho é o do maior dos símbolos
/// possíveis (cópias invisíveis, como o "250%" do zoom): trocar de estado não pode mudar a largura que a barra reservou.
struct ShareButtonLabel: View {
    /// Os símbolos que `ShareDisplay.buttonSymbolName` escolhe; o teste confere que são os mesmos.
    static let symbolNames = ["person.crop.circle.badge.plus", "person.2.fill"]

    let symbolName: String
    let hasWarning: Bool

    var body: some View {
        ZStack {
            ForEach(Self.symbolNames, id: \.self) { icon($0).hidden() }
            icon(symbolName)
                .overlay(alignment: .topTrailing) {
                    if hasWarning {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.orange)
                            .offset(x: 3, y: -2)
                            .accessibilityHidden(true)
                    }
                }
        }
    }

    private func icon(_ name: String) -> some View {
        Label("Compartilhar", systemImage: name).labelStyle(.iconOnly)
    }
}

// MARK: Previews

#Preview("Botão", traits: .fixedLayout(width: 380, height: 100)) {
    ShareButtonGallery()
}

#Preview("Botão (escuro)", traits: .fixedLayout(width: 380, height: 100)) {
    ShareButtonGallery()
        .preferredColorScheme(.dark)
}

/// O botão sem compartilhar, compartilhado e com aviso, na cápsula de vidro da barra.
private struct ShareButtonGallery: View {
    private let states: [(title: String, symbolName: String, hasWarning: Bool)] = [
        ("Não compartilhado", "person.crop.circle.badge.plus", false),
        ("Compartilhado", "person.2.fill", false),
        ("Com aviso", "person.2.fill", true),
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            ForEach(states, id: \.title) { state in
                VStack(spacing: 8) {
                    Button {
                    } label: {
                        ShareButtonLabel(symbolName: state.symbolName, hasWarning: state.hasWarning)
                    }
                    .buttonStyle(.glass)
                    Text(state.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
#endif
