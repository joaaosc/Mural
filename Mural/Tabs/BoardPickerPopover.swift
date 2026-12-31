import MuralKit
import SwiftUI

/// Filtros e ordenação do seletor rápido de murais (`BoardPickerPopover`).
enum BoardPickerScope: Hashable {
    case all
    case open
    case favorites
    case recent
    case folder(UUID)
}

enum BoardPickerFilter {
    /// Quantos murais entram no filtro "Recentes".
    static let recentLimit = 8

    /// Filtra e ordena os murais por escopo e busca (nome do mural ou nome da pasta dele), do mais recente ao mais antigo.
    static func entries(
        from entries: [BoardLibraryEntry], openRoutes: [BoardRoute], organization: LibraryOrganization,
        scope: BoardPickerScope, query: String
    ) -> [BoardLibraryEntry] {
        let sorted = entries.sorted { lhs, rhs in
            if lhs.manifest.updatedAt != rhs.manifest.updatedAt {
                return lhs.manifest.updatedAt > rhs.manifest.updatedAt
            }
            return lhs.manifest.name.localizedStandardCompare(rhs.manifest.name) == .orderedAscending
        }
        let scoped: [BoardLibraryEntry]
        switch scope {
        case .all:
            scoped = sorted
        case .open:
            scoped = sorted.filter { openRoutes.contains($0.route) }
        case .favorites:
            scoped = sorted.filter { organization.isFavorite($0.manifest.id) }
        case .recent:
            scoped = Array(sorted.prefix(recentLimit))
        case .folder(let folderID):
            if let folder = organization.folder(withID: folderID) {
                let ids = Set(folder.boardIDs)
                scoped = sorted.filter { ids.contains($0.manifest.id) }
            } else {
                scoped = sorted
            }
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return scoped }
        return scoped.filter { entry in
            if entry.manifest.name.localizedStandardContains(trimmed) { return true }
            if let folder = folder(for: entry.manifest.id, in: organization),
                folder.name.localizedStandardContains(trimmed)
            {
                return true
            }
            return false
        }
    }

    static func folder(for boardID: BoardID, in organization: LibraryOrganization) -> BoardFolder? {
        organization.folders.first { $0.boardIDs.contains(boardID) }
    }
}

/// Seletor visual de murais ancorado à barra de ferramentas (Escolher Mural · ⇧⌘O).
///
/// Abre sobre o mural atual sem trocar para a galeria de janela inteira, sem painel de arquivo e sem carrossel 3D:
/// busca instantânea por nome ou pasta, filtros rápidos por abertos/favoritos/recentes/pastas e grade de capas com navegação por teclado.
struct BoardPickerPopover: View {
    let tabs: MuralTabs
    let dismiss: () -> Void

    static let width: CGFloat = 520
    static let height: CGFloat = 468
    private static let columns = 2

    @State private var scope: BoardPickerScope = .all
    @State private var query = ""
    @State private var selection: BoardID?
    @FocusState private var isSearchFocused: Bool

    private var library: SidebarLibrary { tabs.sidebarLibrary }
    private var organization: LibraryOrganization { tabs.organization?.organization ?? .empty }
    private var openRoutes: [BoardRoute] { tabs.tabs.map(\.route) }

    var body: some View {
        let entries = library.entries
        let shown = BoardPickerFilter.entries(
            from: entries, openRoutes: openRoutes, organization: organization, scope: scope, query: query)
        let selectedID = resolvedSelection(in: shown)

        VStack(spacing: 0) {
            searchBar(shown: shown, selectedID: selectedID)
            Divider()
            scopeBar(entries: entries)
            Divider()
            gridContent(shown: shown, selectedID: selectedID)
            Divider()
            footer(total: shown.count)
        }
        .frame(width: Self.width, height: Self.height)
        .task(id: tabs.libraryRevision) {
            await library.refreshIfNeeded(revision: tabs.libraryRevision, tabs: tabs)
            requestVisibleCovers(for: library.entries)
        }
        .task {
            isSearchFocused = true
            requestVisibleCovers(for: library.entries)
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            guard !Task.isCancelled else { return }
            if !isSearchFocused { isSearchFocused = true }
        }
        .onChange(of: scope) { _, _ in
            selection = nil
        }
        .onChange(of: query) { _, _ in
            selection = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Escolher Mural")
        .accessibilityIdentifier("board-picker-popover")
    }

    private func searchBar(shown: [BoardLibraryEntry], selectedID: BoardID?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(
                String(localized: "Filtrar murais por nome ou pasta…", comment: "Campo de filtro do seletor de murais"),
                text: $query
            )
            .textFieldStyle(.plain)
            .font(.body)
            .focused($isSearchFocused)
            .onSubmit {
                if let selectedID, let entry = shown.first(where: { $0.manifest.id == selectedID }) {
                    open(entry)
                }
            }
            .onKeyPress(.upArrow) { moveSelection(.up, in: shown, current: selectedID) }
            .onKeyPress(.downArrow) { moveSelection(.down, in: shown, current: selectedID) }
            .onKeyPress(.leftArrow) {
                guard query.isEmpty else { return .ignored }
                return moveSelection(.left, in: shown, current: selectedID)
            }
            .onKeyPress(.rightArrow) {
                guard query.isEmpty else { return .ignored }
                return moveSelection(.right, in: shown, current: selectedID)
            }
            .onExitCommand { dismiss() }
            .accessibilityLabel("Filtrar murais")
            .accessibilityIdentifier("board-picker-search")

            if !query.isEmpty {
                Button("Limpar busca", systemImage: "xmark.circle.fill") {
                    query = ""
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func scopeBar(entries: [BoardLibraryEntry]) -> some View {
        let hasOpen = !openRoutes.isEmpty
        let hasFavorites = entries.contains { organization.isFavorite($0.manifest.id) }
        return ScrollView(.horizontal) {
            HStack(spacing: 6) {
                scopeChip(
                    title: String(localized: "Todos", comment: "Filtro do seletor de murais para todos os murais"),
                    symbol: "square.grid.2x2", tint: nil, target: .all)
                if hasOpen {
                    scopeChip(
                        title: String(localized: "Abertos", comment: "Filtro do seletor de murais para murais abertos em abas"),
                        symbol: "macwindow", tint: nil, target: .open)
                }
                if hasFavorites {
                    scopeChip(
                        title: String(localized: "Favoritos", comment: "Filtro da galeria para os murais favoritos"),
                        symbol: "heart.fill", tint: .red, target: .favorites)
                }
                scopeChip(
                    title: String(localized: "Recentes", comment: "Filtro do seletor de murais para os murais recentes"),
                    symbol: "clock", tint: nil, target: .recent)
                ForEach(organization.folders) { folder in
                    folderChip(folder)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
    }

    private func scopeChip(title: String, symbol: String, tint: Color?, target: BoardPickerScope) -> some View {
        let isSelected = scope == target
        return Button {
            scope = target
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(tint ?? .secondary))
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary),
                in: .capsule
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func folderChip(_ folder: BoardFolder) -> some View {
        let isSelected = scope == .folder(folder.id)
        return Button {
            scope = .folder(folder.id)
        } label: {
            HStack(spacing: 5) {
                switch folder.icon {
                case .emoji(let text):
                    Text(text).font(.caption2)
                case .symbol(let name):
                    Image(systemName: folderSymbolName(name))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? .white : folder.color.folderColor)
                case nil:
                    Image(systemName: "folder.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSelected ? .white : folder.color.folderColor)
                }
                Text(folder.name)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary),
                in: .capsule
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func gridContent(shown: [BoardLibraryEntry], selectedID: BoardID?) -> some View {
        Group {
            if shown.isEmpty {
                ContentUnavailableView {
                    Label(
                        query.isEmpty
                            ? String(localized: "Nenhum mural neste filtro", comment: "Estado vazio do seletor de murais por filtro")
                            : String(localized: "Nenhum mural encontrado", comment: "Estado vazio da busca no seletor de murais"),
                        systemImage: query.isEmpty ? "rectangle.stack" : "magnifyingglass")
                } description: {
                    if !query.isEmpty {
                        Text("Tente outro nome de mural ou pasta.")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: Self.columns),
                            spacing: 12
                        ) {
                            ForEach(shown, id: \.manifest.id) { entry in
                                BoardPickerCard(
                                    entry: entry,
                                    covers: tabs.covers,
                                    folder: BoardPickerFilter.folder(for: entry.manifest.id, in: organization),
                                    isOpen: openRoutes.contains(entry.route),
                                    isCurrent: tabs.selected?.route == entry.route && !tabs.showsGallery,
                                    isFavorite: organization.isFavorite(entry.manifest.id),
                                    isSelected: selectedID == entry.manifest.id,
                                    onSelect: { open(entry) }
                                )
                                .id(entry.manifest.id)
                            }
                        }
                        .padding(14)
                    }
                    .onChange(of: selectedID) { _, id in
                        guard let id else { return }
                        proxy.scrollTo(id)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func footer(total: Int) -> some View {
        HStack {
            Text(
                String(
                    localized: "\(total) murais",
                    comment: "Resumo da quantidade de murais na barra lateral")
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            Spacer()
            Button {
                dismiss()
                tabs.requestNewBoard()
            } label: {
                Label("Novo Mural…", systemImage: "plus")
                    .font(.caption.weight(.medium))
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("board-picker-new-board")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    private func resolvedSelection(in shown: [BoardLibraryEntry]) -> BoardID? {
        if let selection, shown.contains(where: { $0.manifest.id == selection }) {
            return selection
        }
        if let active = tabs.selected?.boardID, shown.contains(where: { $0.manifest.id == active }) {
            return active
        }
        return shown.first?.manifest.id
    }

    private func moveSelection(
        _ direction: GalleryFilter.Direction, in shown: [BoardLibraryEntry], current: BoardID?
    ) -> KeyPress.Result {
        guard !shown.isEmpty else { return .ignored }
        let currentIndex = current.flatMap { id in shown.firstIndex { $0.manifest.id == id } }
        guard let next = GalleryFilter.index(after: currentIndex, moving: direction, count: shown.count, columns: Self.columns)
        else { return .ignored }
        selection = shown[next].manifest.id
        return .handled
    }

    private func open(_ entry: BoardLibraryEntry) {
        dismiss()
        tabs.open(entry.route, title: entry.manifest.name)
        tabs.focusBoard()
    }

    private func requestVisibleCovers(for entries: [BoardLibraryEntry]) {
        tabs.covers?.request(Array(entries.prefix(BoardGalleryView.eagerCoverLimit)), from: .boardPicker)
    }
}

private struct BoardPickerCard: View {
    let entry: BoardLibraryEntry
    let covers: BoardCoverService?
    let folder: BoardFolder?
    let isOpen: Bool
    let isCurrent: Bool
    let isFavorite: Bool
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .topTrailing) {
                    Color.clear
                        .aspectRatio(BoardCoverView.size.width / BoardCoverView.size.height, contentMode: .fit)
                        .overlay { BoardCoverThumbnail(entry: entry, cover: covers?[entry.manifest.id], cornerRadius: 8) }
                    badges
                        .padding(6)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.manifest.name)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text(entry.manifest.updatedAt, format: .relative(presentation: .named))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let folder {
                            Text(verbatim: "·")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Circle()
                                .fill(folder.color.folderColor)
                                .frame(width: 6, height: 6)
                                .accessibilityHidden(true)
                            Text(folder.name)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding(7)
            .background(cardBackground, in: .rect(cornerRadius: 11))
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(
                        isSelected ? AnyShapeStyle(.tint) : isCurrent ? AnyShapeStyle(.tint.opacity(0.45)) : AnyShapeStyle(.clear),
                        lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, onSelect)
    }

    @ViewBuilder
    private var badges: some View {
        HStack(spacing: 4) {
            if isCurrent {
                Text("Atual", comment: "Selo do mural ativo no seletor de murais")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.tint, in: .capsule)
            } else if isOpen {
                Text("Aberto", comment: "Selo de mural aberto em outra aba no seletor de murais")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.regularMaterial, in: .capsule)
            }
            if isFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .padding(4)
                    .background(.regularMaterial, in: .circle)
            }
        }
    }

    private var cardBackground: AnyShapeStyle {
        if isSelected { return AnyShapeStyle(.tint.opacity(0.10)) }
        if isHovering { return AnyShapeStyle(.fill.quaternary) }
        return AnyShapeStyle(.clear)
    }

    private var accessibilityLabel: String {
        var parts = [entry.manifest.name]
        if let folder { parts.append(folder.name) }
        if isCurrent {
            parts.append(String(localized: "Atual", comment: "Selo do mural ativo no seletor de murais"))
        } else if isOpen {
            parts.append(String(localized: "Aberto", comment: "Selo de mural aberto em outra aba no seletor de murais"))
        }
        return parts.joined(separator: ", ")
    }
}
