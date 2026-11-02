import MuralKit
import SwiftUI

/// O cabeçalho de uma seção da barra lateral: o ícone (pastas e favoritos), o título e a contagem à direita. O cabeçalho de
/// uma pasta de murais recebe murais arrastados da lista e tem o menu da pasta (renomear, cor, apagar).
struct SidebarSectionHeader: View {
    let section: SidebarSections.Section
    /// Ações da pasta; só valem no cabeçalho de uma pasta.
    var onRenameFolder: () -> Void = {}
    var onRecolorFolder: (TagColor) -> Void = { _ in }
    var onDeleteFolder: () -> Void = {}
    /// Um mural solto sobre o cabeçalho da pasta.
    var onDropBoard: (BoardID) -> Void = { _ in }

    @State private var isDropTargeted = false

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
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(section.entries.count == 1 ? "1 mural" : "\(section.entries.count) murais")
        .accessibilityIdentifier(identifier)
    }

    private var row: some View {
        HStack(spacing: 6) {
            icon
            Text(section.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(section.entries.count, format: .number)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .background(dropHighlight, in: .rect(cornerRadius: 8))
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
            SidebarSectionIcon(systemName: "folder.fill", color: folder.color.color)
        case .favorites:
            SidebarSectionIcon(systemName: "heart.fill", color: TagColor.red.color)
        case .open, .recent, .others, .results:
            EmptyView()
        }
    }

    @ViewBuilder
    private func folderMenu(_ folder: BoardFolder) -> some View {
        Button("Renomear…", action: onRenameFolder)
        Menu("Cor") {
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

    private var dropHighlight: AnyShapeStyle {
        isDropTargeted ? AnyShapeStyle(.tint.opacity(0.2)) : AnyShapeStyle(.clear)
    }
}

/// O símbolo branco num círculo da cor da seção.
private struct SidebarSectionIcon: View {
    let systemName: String
    let color: Color

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 18, height: 18)
            .background(color, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Só o cabeçalho de uma pasta aceita murais arrastados; os outros nem viram destino, para o realce não enganar.
private struct FolderDropTarget: ViewModifier {
    @Binding var isTargeted: Bool
    let onDropBoard: (BoardID) -> Void

    func body(content: Content) -> some View {
        content
            .dropDestination(for: BoardDragToken.self) { tokens, _ in
                isTargeted = false
                for token in tokens { onDropBoard(token.boardID) }
            }
            .onDropSessionUpdated { session in
                switch session.phase {
                case .entering, .active: isTargeted = true
                default: isTargeted = false
                }
            }
    }
}
