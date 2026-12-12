import MuralKit
import SwiftUI

/// Uma linha da barra lateral: a capa em miniatura, o nome do mural, quando foi atualizado e, se for do iCloud, um
/// selo discreto. O fundo fica destacado quando ele é a aba ativa. O chevron à direita (com o ponteiro em cima, ou sempre
/// que expandida) abre o resumo do mural por tipo de cartão.
struct SidebarMuralRow: View {
    let entry: BoardLibraryEntry
    let isSelected: Bool
    /// O papel da pessoa no mural do iCloud (`MuralTabs.role(for:)`): `nil` num mural só deste Mac.
    let role: BoardCloudInfo.Database?
    /// A capa já desenhada; `nil` enquanto não há.
    var cover: CGImage?
    /// Favoritos e pastas, para o menu de contexto; `nil` nas prévias.
    var organization: LibraryOrganizationModel?
    /// O resumo está aberto embaixo da linha.
    var isExpanded = false
    /// O resumo do modelo vivo, quando o mural está aberto numa aba.
    var liveSummary: BoardSummary?
    /// Lê o resumo do mural fechado (com cache por revisão).
    var loadSummary: () async -> BoardSummary? = { nil }
    var onToggleExpanded: () -> Void = {}
    var action: () -> Void
    /// "Renomear…"; `nil` esconde o item (rascunho, mural só para leitura).
    var onRename: (() -> Void)?
    var onDelete: () -> Void
    var onRemoveFromICloud: () -> Void

    /// Tamanho da miniatura: a proporção da capa (`BoardCoverView.size`, 8:5).
    static let coverSize = CGSize(width: 40, height: 25)

    @State private var isHovering = false
    @State private var isNamingFolder = false
    @State private var loadedSummary: BoardSummary?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                mainButton
                expandButton
            }
            if isExpanded, let summary = liveSummary ?? loadedSummary {
                BoardSummaryView(summary: summary)
                    .padding(.leading, 8 + Self.coverSize.width + 8)
                    .padding(.trailing, 8)
                    .padding(.bottom, 6)
                    // O resumo ocupa boa parte da linha expandida: clicar nele abre o mural, como o nome. Só informativo
                    // para o VoiceOver, que segue com o botão principal como o "abrir".
                    .contentShape(.rect)
                    .onTapGesture(perform: action)
            }
        }
        // Preenchimentos por cor com opacidade, e não `.fill.*`: a lista rola sob a máscara de dissolução, que isola a camada, e os
        // estilos de preenchimento do sistema perdem a vibrância ali e saem quase pretos no escuro (medido em 10/11).
        .background {
            if isSelected {
                SelectionHighlight(shape: .rect(cornerRadius: 8), opacity: 0.14)
            } else if isHovering {
                RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07))
            }
        }
        .onHover { isHovering = $0 }
        // Só lê o disco expandida, e de novo quando a revisão do conteúdo muda ou quando o resumo ao vivo some (o mural fechou:
        // sem isto, o resumo ficaria com o do disco de antes das últimas edições).
        .task(id: isExpanded ? SummaryTaskKey(revision: entry.manifest.contentRevision, hasLive: liveSummary != nil) : nil) {
            guard isExpanded, liveSummary == nil else { return }
            loadedSummary = await loadSummary()
        }
    }

    /// Aparece com o ponteiro na linha ou com ela expandida; o espaço fica sempre reservado, para o nome não pular.
    private var expandButton: some View {
        Button(action: onToggleExpanded) {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: isExpanded)
                // 20 pt de largura é o piso do alvo de clique no macOS; o recuo à direita encolheu 2 pt para a linha não mudar.
                .frame(width: 20, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .focusable(false)
        // Fora do Tab de propósito: ← e → na linha expandem e recolhem, como no Finder; a seta é para o ponteiro e o VoiceOver.
        .opacity(isHovering || isExpanded ? 1 : 0)
        .padding(.trailing, 2)
        .help(isExpanded ? "Ocultar o resumo do mural" : "Mostrar o resumo do mural")
        .accessibilityLabel(isExpanded ? "Ocultar resumo de \(entry.manifest.name)" : "Mostrar resumo de \(entry.manifest.name)")
        .accessibilityValue(isExpanded ? "Expandido" : "Recolhido")
        .accessibilityIdentifier("sidebar-row-expand-\(entry.manifest.id.rawValue.uuidString)")
    }

    private var mainButton: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                thumbnail
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.manifest.name)
                        .lineLimit(1)
                    Text(entry.manifest.updatedAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                badge
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disclosureKeys(isExpanded: isExpanded, toggle: onToggleExpanded)
        // O rótulo é só o nome (os testes de interface e o VoiceOver acham o mural por ele); a data vai no valor.
        .accessibilityLabel(entry.manifest.name)
        .accessibilityValue(Self.spokenValue(updatedAt: entry.manifest.updatedAt, role: role))
        .contextMenu {
            BoardEntryMenu(
                entry: entry, role: role, organization: organization, onOpen: action, onRename: onRename, onDelete: onDelete,
                onRemoveFromICloud: onRemoveFromICloud, onNewFolder: { isNamingFolder = true })
        }
        .newFolderSheet(isPresented: $isNamingFolder, boardID: entry.manifest.id, organization: organization)
        // Arrastar a linha até o cabeçalho de uma pasta de murais a guarda lá.
        .draggable(BoardReference(boardID: entry.manifest.id)) {
            Label(entry.manifest.name, systemImage: "rectangle.on.rectangle")
                .padding(6)
        }
        .accessibilityIdentifier(
            entry.route.isDraft
                ? "welcome-draft-entry" : "saved-board-entry-\(entry.manifest.id.rawValue.uuidString)"
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// A capa, ou um quadro na cor do mural com o símbolo do tipo enquanto ela não chega.
    @ViewBuilder
    private var thumbnail: some View {
        Group {
            if let cover {
                Image(decorative: cover, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ThemeFill(\.canvas, in: Rectangle())
                    .overlay {
                        Image(systemName: entry.route.isDraft ? "doc.badge.clock" : "rectangle.on.rectangle")
                            .font(.caption2)
                            .foregroundStyle(.tint)
                    }
            }
        }
        .frame(width: Self.coverSize.width, height: Self.coverSize.height)
        .clipShape(.rect(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.quaternary))
        .accessibilityHidden(true)
    }

    /// Só com significado: compartilhado por outra pessoa ou guardado no iCloud da pessoa.
    @ViewBuilder
    private var badge: some View {
        switch role {
        case .shared:
            Image(systemName: "person.2")
                .foregroundStyle(.secondary)
                .help("Compartilhado pelo iCloud")
                .accessibilityLabel("Compartilhado")
        case .private:
            Image(systemName: "icloud")
                .foregroundStyle(.secondary)
                .help("No iCloud")
                .accessibilityLabel("No iCloud")
        case nil:
            EmptyView()
        }
    }

    /// A data da última mudança e, com papel no iCloud, "Compartilhado" ou "No iCloud": o selo é só um ícone.
    static func spokenValue(updatedAt: Date, role: BoardCloudInfo.Database?) -> String {
        let date = updatedAt.formatted(.relative(presentation: .named))
        switch role {
        case .shared:
            return String(localized: "\(date), Compartilhado", comment: "Valor de acessibilidade: data e mural compartilhado")
        case .private:
            return String(localized: "\(date), No iCloud", comment: "Valor de acessibilidade: data e mural no iCloud")
        case nil: return date
        }
    }
}

#if DEBUG
#Preview("Linhas da barra lateral") {
    let now = Date.now
    func entry(_ name: String, hoursAgo: Double, cloud: BoardCloudInfo? = nil, draft: Bool = false) -> BoardLibraryEntry {
        let id = BoardID()
        return BoardLibraryEntry(
            manifest: BoardManifest(id: id, name: name, updatedAt: now.addingTimeInterval(-hoursAgo * 3_600), cloud: cloud),
            route: draft ? .welcomeDraft(id) : .saved(id))
    }
    return VStack(alignment: .leading, spacing: 2) {
        SidebarMuralRow(
            entry: entry("Viagem para Lisboa", hoursAgo: 2), isSelected: true, role: nil, action: {}, onDelete: {},
            onRemoveFromICloud: {})
        SidebarMuralRow(
            entry: entry("Casa nova", hoursAgo: 30), isSelected: false, role: .shared, action: {}, onDelete: {},
            onRemoveFromICloud: {})
        SidebarMuralRow(
            entry: entry("Receitas da família com um nome bem comprido", hoursAgo: 200), isSelected: false, role: .private,
            action: {}, onDelete: {}, onRemoveFromICloud: {})
        SidebarMuralRow(
            entry: entry("Rascunho de exemplo", hoursAgo: 0.1, draft: true), isSelected: false, role: nil, action: {},
            onDelete: {}, onRemoveFromICloud: {})
    }
    .padding(10)
    .frame(width: MuralsSidebar.width)
    .background { SidebarGlass() }
}
#endif

/// Quando o resumo do disco precisa ser lido de novo.
private struct SummaryTaskKey: Hashable {
    let revision: Int
    let hasLive: Bool
}
