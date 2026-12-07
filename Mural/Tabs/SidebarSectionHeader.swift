import MuralKit
import SwiftUI

/// O cabeçalho de uma seção da barra lateral: o chevron que recolhe e expande, o ícone (pastas e favoritos), o título e a
/// contagem à direita. O cabeçalho de uma pasta de murais recebe murais arrastados da lista e tem o menu da pasta (renomear,
/// cor, apagar).
///
/// Dois botões, e não um: o chevron só recolhe; o resto da linha é a ação principal do cabeçalho (`onSelect`). Os dois entram na
/// sequência do Tab de quem usa "Acesso total pelo teclado" (→ expande, ← recolhe); o clique não dá o teclado a eles, e o ⌘V
/// continua chegando ao mural.
struct SidebarSectionHeader: View {
    let section: SidebarSections.Section
    /// Recolhe ou expande a seção.
    var onToggleCollapsed: () -> Void = {}
    /// A galeria mostra o filtro deste cabeçalho: o título fica destacado.
    var isFilterSelected = false
    /// O clique no título.
    var onSelect: () -> Void = {}
    /// Ações da pasta; só valem no cabeçalho de uma pasta.
    var onRenameFolder: () -> Void = {}
    var onRecolorFolder: (TagColor?) -> Void = { _ in }
    var onDeleteFolder: () -> Void = {}
    /// Um mural solto sobre o cabeçalho da pasta.
    var onDropBoard: (BoardID) -> Void = { _ in }

    @State private var isDropTargeted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if case .folder(let folder) = section.kind {
                row
                    .contextMenu { folderMenu(folder) }
                    .modifier(FolderDropTarget(isTargeted: $isDropTargeted, onDropBoard: onDropBoard))
            } else {
                row
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Os resultados da busca não recolhem: sem seta, e as setas do teclado passam adiante.
    private var canCollapse: Bool { section.kind != .results }

    private var row: some View {
        HStack(spacing: 2) {
            if section.kind != .results {
                chevron
            }
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    icon
                    Text(section.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(section.entries.count, format: .number)
                        .font(.caption.monospacedDigit())
                        // O mesmo tom do título: no terceiro nível a contagem sumia sobre o vidro (1,6:1 no claro, 1,1:1 no escuro).
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disclosureKeys(isExpanded: !section.isCollapsed, isEnabled: canCollapse, toggle: onToggleCollapsed)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(headerLabel)
            .accessibilityValue(
                String(
                    localized: "\(section.entries.count) murais",
                    comment: "Contagem acessível de murais na seção; count é a quantidade de itens")
            )
            .accessibilityAddTraits(isFilterSelected ? [.isHeader, .isSelected] : .isHeader)
            .accessibilityIdentifier(identifier)
        }
        // Sem seta (resultados da busca) o recuo de 2 pt continua, para o título não andar.
        .padding(.leading, section.kind == .results ? 2 : 0)
        .padding(.trailing, 8)
        .background(rowBackground, in: .rect(cornerRadius: 8))
    }

    /// Aponta para a direita recolhida e gira para baixo ao expandir, como no Finder; com Reduzir Movimento, troca sem girar.
    private var chevron: some View {
        Button(action: onToggleCollapsed) {
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(section.isCollapsed ? 0 : 90))
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: section.isCollapsed)
                // 20 pt de largura é o piso do alvo de clique no macOS (HIG › Pointing devices); os 2 pt a mais saem do recuo à esquerda.
                .frame(width: 20, height: 22)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disclosureKeys(isExpanded: !section.isCollapsed, toggle: onToggleCollapsed)
        .help(section.isCollapsed ? "Expandir \(section.title)" : "Recolher \(section.title)")
        .accessibilityLabel(section.isCollapsed ? "Expandir \(section.title)" : "Recolher \(section.title)")
        .accessibilityValue(section.isCollapsed ? "Recolhida" : "Expandida")
        .accessibilityIdentifier("sidebar-section-toggle-\(section.id)")
    }

    /// O título; numa pasta com cor ou ícone próprios, eles vêm ao fim, entre parênteses (estado no rótulo).
    private var headerLabel: String {
        if case .folder(let folder) = section.kind, let appearance = folder.appearanceDescription {
            return String(
                localized: "\(section.title) (\(appearance))",
                comment: "Rótulo acessível de uma pasta, incluindo cor ou ícone; o nome é fornecido pela pessoa")
        }
        return section.title
    }

    private var identifier: String {
        if case .folder(let folder) = section.kind { return "sidebar-folder-\(folder.id.uuidString)" }
        return "sidebar-section-\(section.id)"
    }

    /// Pastas na cor delas e favoritos com o coração vermelho, num círculo, como as listas do Lembretes; as outras seções só
    /// têm o título.
    @ViewBuilder
    private var icon: some View {
        switch section.kind {
        case .folder(let folder):
            SidebarSectionIcon(icon: folder.icon, color: folder.color)
        case .favorites:
            SidebarSectionIcon(icon: .symbol("heart.fill"), color: .red)
        case .open, .recent, .others, .results:
            EmptyView()
        }
    }

    @ViewBuilder
    private func folderMenu(_ folder: BoardFolder) -> some View {
        Button("Renomear…", action: onRenameFolder)
            .accessibilityIdentifier("sidebar-rename-folder")
        Menu("Cor") {
            Toggle(isOn: Binding(get: { folder.color == nil }, set: { if $0 { onRecolorFolder(nil) } })) {
                Label("Automática", systemImage: "circle.slash")
            }
            ForEach(TagColor.allCases) { color in
                Toggle(isOn: Binding(get: { folder.color == color }, set: { if $0 { onRecolorFolder(color) } })) {
                    Label(color.displayName, systemImage: color.symbolName)
                }
            }
        }
        Divider()
        Button("Apagar Pasta…", role: .destructive, action: onDeleteFolder)
            .accessibilityIdentifier("sidebar-delete-folder")
    }

    private var rowBackground: AnyShapeStyle {
        if isDropTargeted { return AnyShapeStyle(.tint.opacity(0.2)) }
        // Cor com opacidade, não `.fill.*`: a lista rola sob a máscara de dissolução, que tira a vibrância do preenchimento do sistema.
        if isFilterSelected { return AnyShapeStyle(Color.primary.opacity(0.10)) }
        return AnyShapeStyle(.clear)
    }
}

/// O símbolo (branco ou escuro, o que se lê na cor) ou o emoji num círculo da cor da seção. Sem ícone, a pasta mostra `folder.fill`.
private struct SidebarSectionIcon: View {
    let icon: BoardFolderIcon?
    /// `nil` é "Automática": a cor de destaque do sistema.
    let color: TagColor?

    var body: some View {
        Group {
            switch icon {
            case .emoji(let text):
                Text(text).font(.system(size: 10))
            case .symbol(let name):
                Image(systemName: folderSymbolName(name)).font(.system(size: 9, weight: .semibold))
                    .glyphColor(on: color.folderColor)
            case nil:
                Image(systemName: "folder.fill").font(.system(size: 9, weight: .semibold)).glyphColor(on: color.folderColor)
            }
        }
        .frame(width: 18, height: 18)
        .background(color.folderColor, in: .circle)
        .repaintsOnAccentChange()
        .accessibilityHidden(true)
    }
}

/// Só o cabeçalho de uma pasta aceita murais arrastados; os outros nem viram destino, para o realce não enganar.
private struct FolderDropTarget: ViewModifier {
    @Binding var isTargeted: Bool
    let onDropBoard: (BoardID) -> Void

    func body(content: Content) -> some View {
        content
            // O realce vem do próprio destino, que só reage ao tipo do mural: texto solto arrastado para cá não o acende.
            .dropDestination(for: BoardReference.self) { references, _ in
                for reference in references { onDropBoard(reference.boardID) }
                return !references.isEmpty
            } isTargeted: {
                isTargeted = $0
            }
    }
}
