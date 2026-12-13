#if DEBUG
import Foundation
import MuralKit
import MuralSync
import SwiftUI

/// O que o botão Compartilhar e o popover mostram de um mural: o papel da pessoa, quem tem acesso e o estado da sincronização.
/// Função pura dos fatos do mural, sem interface.
nonisolated struct ShareDisplay: Equatable {
    /// O papel da pessoa no mural.
    enum Role: Equatable {
        /// Mural só deste Mac.
        case local
        /// Mural da própria pessoa no iCloud (banco privado): ela convida e pode tirá-lo do iCloud.
        case owner
        /// Mural recebido por convite. `ownerName` é quem compartilhou, se o iCloud disse. Quem recebe só vê.
        case guest(ownerName: String?)
    }

    /// Uma pessoa convidada, como a lista do popover a mostra.
    struct Participant: Identifiable, Equatable {
        var id: String
        var name: String
        /// "pode editar", "pode ver" ou "convite pendente".
        var detail: String

        init(_ participant: ShareSummary.Participant, index: Int) {
            id = participant.userRecordName ?? "participante-\(index)"
            name =
                participant.displayName
                ?? String(
                    localized: "Convidado", comment: "Nome de reserva de uma pessoa convidada para um mural quando o iCloud não diz o nome")
            // A permissão real: convites antigos criados com edição continuam assim no servidor.
            detail =
                !participant.isAccepted
                ? String(
                    localized: "convite pendente",
                    comment: "Estado de uma pessoa convidada que ainda não aceitou, na lista do popover Compartilhar")
                : participant.permission == .readWrite
                    ? String(localized: "pode editar", comment: "Permissão de uma pessoa convidada, na lista do popover Compartilhar")
                    : String(localized: "pode ver", comment: "Permissão de uma pessoa convidada, na lista do popover Compartilhar")
        }
    }

    var boardName: String
    var role: Role
    /// Quem foi convidado. Só o dono tem a lista; o convidado e o mural local ficam com ela vazia.
    var participants: [Participant]
    /// Qualquer pessoa com o link entra no mural (só o dono vê isso).
    var hasPublicLink = false
    var status: SyncStatusDisplay
    var accountAvailable: Bool

    /// - Parameters:
    ///   - boardName: o nome do mural.
    ///   - cloud: o `cloud` do manifesto; `nil` num mural só deste Mac.
    ///   - share: o convite do mural em `CloudSyncController.shareStates`.
    ///   - issue: o aviso do mural em `CloudSyncController.issues`.
    ///   - isSending: o mural está em `CloudSyncController.sendingBoards`.
    ///   - accountAvailable: `CloudSyncController.accountAvailable`.
    init(
        boardName: String, cloud: BoardCloudInfo?, share: ShareSummary?, issue: SyncIssue?, isSending: Bool, accountAvailable: Bool
    ) {
        self.boardName = boardName
        self.accountAvailable = accountAvailable
        status = SyncStatusDisplay(issue: issue, isInCloud: cloud != nil, isSending: isSending, accountAvailable: accountAvailable)
        var role = Role.local
        var participants: [Participant] = []
        var hasPublicLink = false
        if let cloud {
            switch cloud.database {
            case .private:
                role = .owner
                participants = (share?.participants ?? []).enumerated().map { Participant($0.element, index: $0.offset) }
                hasPublicLink = share.map { $0.publicPermission != .none } ?? false
            case .shared:
                role = .guest(ownerName: cloud.ownerDisplayName ?? share?.ownerDisplayName)
            }
        }
        self.role = role
        self.participants = participants
        self.hasPublicLink = hasPublicLink
    }

    /// O mural está compartilhado: foi recebido por convite, ou o convite tem ao menos uma pessoa (aceita ou pendente).
    var isShared: Bool {
        switch role {
        case .local: false
        case .owner: !participants.isEmpty || hasPublicLink
        case .guest: true
        }
    }

    /// O símbolo do botão da barra: duas pessoas quando o mural é compartilhado, e o convite quando ainda não.
    var buttonSymbolName: String {
        isShared ? "person.2.fill" : "person.crop.circle.badge.plus"
    }

    /// O rótulo de acessibilidade do botão: o mural e o estado da sincronização.
    var accessibilityLabel: String {
        String(
            localized: "Compartilhar \(boardName), \(status.text)",
            comment: "Rótulo de acessibilidade do botão Compartilhar: o nome do mural e o estado da sincronização com o iCloud")
    }
}

/// O popover do botão Compartilhar: o estado da sincronização, quem tem acesso e as ações do papel da pessoa no mural.
struct SharePopover: View {
    let display: ShareDisplay
    var onRemoveFromICloud: () -> Void = {}
    var onLeave: () -> Void = {}
    /// O mural a entregar ao compartilhamento do sistema, para o botão "Convidar pessoas…" (ou "Gerenciar pessoas…", quando o item já
    /// traz o convite). `nil` com o iCloud falso ou num mural que não pode ser convidado (o rascunho de exemplo): sem botão.
    var shareItem: BoardShareItem?

    private var isOwner: Bool { display.role == .owner }

    private var isGuest: Bool {
        if case .guest = display.role { true } else { false }
    }

    // As ações falam com o iCloud: sem conta, o popover só explica. Quem recebeu o convite não convida outras pessoas.
    private var showsInvite: Bool { display.accountAvailable && !isGuest && shareItem != nil }
    private var showsRemoveFromICloud: Bool { display.accountAvailable && isOwner }
    private var showsLeave: Bool { display.accountAvailable && isGuest }
    private var hasActions: Bool { showsInvite || showsRemoveFromICloud || showsLeave }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Compartilhar “\(display.boardName)”")
                .font(.headline)
                .lineLimit(2)
            statusLine
            Divider()
            access
            if hasActions {
                Divider()
                actions
            }
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("share-popover")
    }

    private var statusLine: some View {
        Label(display.status.text, systemImage: display.status.symbolName)
            .font(.callout)
            .foregroundStyle(display.status.isWarning ? Color.orange : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("share-status")
    }

    /// Quem tem acesso: para o dono, a lista de convidados (ou só ele); para quem recebeu o convite, de quem veio e o que pode fazer.
    @ViewBuilder
    private var access: some View {
        switch display.role {
        case .guest(let ownerName):
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    ownerName.map {
                        String(
                            localized: "Compartilhado por \($0)",
                            comment: "Popover Compartilhar: o valor é o nome de quem compartilhou o mural")
                    }
                        ?? String(
                            localized: "Compartilhado com você",
                            comment: "Popover Compartilhar: mural recebido por convite, sem o nome de quem compartilhou"))
                Text("Você só pode ver")
                    .foregroundStyle(.secondary)
            }
            .font(.callout)
            .accessibilityIdentifier("share-access")
        case .local, .owner:
            if display.participants.isEmpty && !display.hasPublicLink {
                Text("Só você tem acesso")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("share-access")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    if display.hasPublicLink {
                        Text("Qualquer pessoa com o link pode ver")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("share-public-link")
                    }
                    ForEach(display.participants) { participant in
                        HStack(alignment: .firstTextBaseline) {
                            Text(participant.name)
                            Spacer(minLength: 12)
                            Text(participant.detail)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("share-participant")
                    }
                }
                .font(.callout)
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if showsInvite, let shareItem {
                ShareLink(item: shareItem, preview: SharePreview(display.boardName)) {
                    Text(shareItem.share == nil ? "Convidar pessoas…" : "Gerenciar pessoas…")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("share-invite-button")
            }
            if showsRemoveFromICloud {
                Button(action: onRemoveFromICloud) {
                    Text("Tirar do iCloud…")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("share-remove-from-icloud-button")
            }
            if showsLeave {
                Button(role: .destructive, action: onLeave) {
                    Text("Sair do mural compartilhado…")
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("share-leave-button")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }

}

// MARK: Previews

#Preview("Popover", traits: .fixedLayout(width: 1040, height: 340)) {
    SharePopoverGallery()
}

#Preview("Popover (escuro)", traits: .fixedLayout(width: 1040, height: 340)) {
    SharePopoverGallery()
        .preferredColorScheme(.dark)
}

/// Os murais de exemplo das galerias.
private enum SharePopoverSamples {
    static let zone = CloudZoneID(name: "mural-de-exemplo")

    static let ownerShared = ShareDisplay(
        boardName: "Viagem a Lisboa",
        cloud: BoardCloudInfo(
            database: .private, zoneName: zone.name, zoneOwnerName: CloudZoneID.defaultOwnerName, permission: .owner),
        share: ShareSummary(
            zone: zone, currentUserPermission: .owner,
            participants: [
                .init(displayName: "Bia Souza", userRecordName: "bia", permission: .readWrite, isAccepted: true),
                .init(displayName: "Caio", userRecordName: "caio", permission: .readOnly, isAccepted: true),
                .init(displayName: nil, userRecordName: "pendente", permission: .readWrite, isAccepted: false),
            ]),
        issue: nil, isSending: false, accountAvailable: true)

    static let guestReadOnly = ShareDisplay(
        boardName: "Receitas da família",
        cloud: BoardCloudInfo(
            database: .shared, zoneName: zone.name, zoneOwnerName: "dono", ownerDisplayName: "Ana Lima", permission: .readOnly),
        share: nil, issue: .readOnly, isSending: false, accountAvailable: true)

    static let withoutAccount = ShareDisplay(
        boardName: "Ideias soltas", cloud: nil, share: nil, issue: nil, isSending: false, accountAvailable: false)
}

/// O popover como o dono (mural compartilhado), o convidado que só vê e quem está sem conta do iCloud, lado a lado.
private struct SharePopoverGallery: View {
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(
                [SharePopoverSamples.ownerShared, SharePopoverSamples.guestReadOnly, SharePopoverSamples.withoutAccount],
                id: \.boardName
            ) { display in
                SharePopover(display: display)
                    .background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background)
    }
}
#endif
