import MuralKit
import SwiftUI

/// Como a galeria mostra os murais; guardado em `@AppStorage("galleryLayout")`.
enum BoardGalleryLayout: String {
    case grid
    case list

    static let storageKey = "galleryLayout"
}

/// A galeria de murais, no lugar do mural quando não há abas ou quando a pessoa a liga pela barra de ferramentas. Mostra os
/// murais do filtro escolhido na barra lateral (todos, favoritos, abertos ou uma pasta), em grade de capas ou em lista, já
/// filtrados pela busca da barra lateral. Clique ou Return abre o mural numa aba; as setas andam pela seleção.
struct BoardGalleryView: View {
    let tabs: MuralTabs

    @AppStorage(BoardGalleryLayout.storageKey) private var layout = BoardGalleryLayout.grid
    @State private var entries: [BoardLibraryEntry] = []
    @State private var isLoaded = false
    @State private var error: String?
    @State private var unreadable: [BoardLibraryIssue] = []
    @State private var isShowingUnreadable = false
    /// O mural destacado pelo teclado.
    @State private var selection: BoardID?
    /// Murais com a célula na tela, para pedir só as capas visíveis. Fora da observação: ver `GalleryVisibleCells`.
    @State private var cells = GalleryVisibleCells()
    /// Os murais mostrados agora, na ordem da galeria; os pedidos de capa com atraso leem daqui, não de uma cópia velha.
    @State private var latestShown = ShownBoards()
    /// A última lista filtrada e ordenada: o corpo não a refaz se nada do que ela depende mudou.
    @State private var shownCache = GalleryShownCache()
    /// Colunas da grade agora (a largura mudava a cada quadro do redimensionamento; só as colunas importam, na seta do teclado).
    @State private var gridColumns = 1
    /// O mural cuja folha "Nova Pasta…" (menu "Mover para") está aberta.
    @State private var folderSheetBoard: BoardID?
    @FocusState private var isFocused: Bool

    /// Grade adaptável: colunas de pelo menos 220 pt, quantas couberem.
    static let minimumCellWidth: CGFloat = 220
    static let spacing: CGFloat = 16
    /// Até este número de murais as capas são pedidas todas de uma vez; acima dele, só as das células na tela (o serviço de
    /// capas guarda cerca de 30 na memória).
    static let eagerCoverLimit = 30
    static let listCoverSize = CGSize(width: 56, height: 35)

    /// A busca da barra lateral (texto ou fichas) deixa na galeria só os murais com algum resultado, pelo nome ou pelo conteúdo;
    /// `nil` sem busca.
    private var searchText: String { tabs.search?.query.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    /// "3 murais com “cadeira”": diz que a galeria está filtrada e por quê. Só fichas: "3 murais com os filtros".
    private func filteredTitle(count: Int) -> String {
        if searchText.isEmpty {
            return String(
                localized: "\(count) murais com os filtros",
                comment: "Título da galeria filtrada; count é a quantidade de murais mostrados")
        }
        return String(
            localized: "\(count) murais com “\(searchText)”",
            comment:
                "Título da galeria durante a busca; o primeiro valor é a quantidade de murais mostrados e o segundo é o texto digitado na busca"
        )
    }

    var body: some View {
        let organization = tabs.organization?.organization ?? .empty
        let filter = tabs.galleryFilter
        let matching = tabs.search?.matchingBoardIDs(in: entries)
        let isSearching = matching != nil
        let shown = shownCache.shown(
            for: GalleryShownInputs(
                entries: entries, filter: filter, openRoutes: tabs.tabs.map(\.route), organization: organization,
                matching: matching))
        ScrollViewReader { proxy in
            // As células são identificadas pelo `BoardID` (o `id` do `ForEach`): é por ele que `scrollTo` as acha, mesmo as que o
            // contêiner preguiçoso ainda não criou.
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header(
                        title: isSearching ? filteredTitle(count: shown.count) : filter.title(in: organization), count: shown.count,
                        isSearching: isSearching)
                    switch layout {
                    case .grid: grid(shown)
                    case .list: list(shown)
                    }
                    // O mesmo aviso da barra lateral: sem ele, a galeria escondia que há murais que não puderam ser lidos.
                    if !unreadable.isEmpty {
                        Button {
                            isShowingUnreadable = true
                        } label: {
                            Label(UnreadableNotice.title(for: unreadable), systemImage: "exclamationmark.triangle")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help("Ver quais murais não puderam ser lidos")
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // As setas movem a seleção; a galeria rola até ela (o mínimo, sem centralizar) em vez de deixá-la fora da tela.
            .onChange(of: selection) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
        .overlay { emptyState(shown: shown, isSearching: isSearching) }
        .alert(UnreadableNotice.title(for: unreadable), isPresented: $isShowingUnreadable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                unreadable.map { issue in
                    String(localized: "\(issue.packageName): \(issue.reason)", comment: "Uma linha da lista de erros de murais ilegíveis")
                }.joined(separator: "\n"))
        }
        // Uma folha lê a cor: lida aqui, mudar o tema refazia a galeria inteira.
        .background { ThemeFill(\.canvas, in: Rectangle()).ignoresSafeArea() }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) { move(.left, in: shown) }
        .onKeyPress(.rightArrow) { move(.right, in: shown) }
        .onKeyPress(.upArrow) { move(.up, in: shown) }
        .onKeyPress(.downArrow) { move(.down, in: shown) }
        .onKeyPress(.return) {
            guard let selection, let entry = shown.first(where: { $0.manifest.id == selection }) else { return .ignored }
            open(entry)
            return .handled
        }
        .onAppear { isFocused = true }
        .task(id: tabs.libraryRevision) { await refresh() }
        .onChange(of: shown.map(\.manifest.id), initial: true) { _, _ in
            latestShown.entries = shown
            requestCovers()
        }
        .onDisappear { cells.cancel() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Galeria de murais")
        .accessibilityIdentifier("board-gallery")
    }

    // MARK: Partes

    private func header(title: String, count: Int, isSearching: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("gallery-title")
            Text(
                String(
                    localized: "\(count) murais",
                    comment: "Contagem de murais mostrados na galeria")
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("gallery-count")
            Spacer()
            // Sem o campo à vista (modo Desenhar, lista escondida) a galeria filtrada precisaria de outro jeito de voltar.
            if isSearching {
                Button("Limpar Busca") { tabs.search?.clear() }
                    .accessibilityIdentifier("gallery-clear-search")
            }
        }
    }

    private func grid(_ shown: [BoardLibraryEntry]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Self.minimumCellWidth), spacing: Self.spacing, alignment: .top)],
            alignment: .leading, spacing: Self.spacing
        ) {
            ForEach(shown, id: \.manifest.id) { entry in
                cell(entry) { GalleryGridCell(entry: entry, covers: tabs.covers, isFavorite: isFavorite(entry)) }
            }
        }
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            let columns = GalleryFilter.columns(width: $0, minimum: Self.minimumCellWidth, spacing: Self.spacing)
            if columns != gridColumns { gridColumns = columns }
        }
    }

    private func list(_ shown: [BoardLibraryEntry]) -> some View {
        LazyVStack(alignment: .leading, spacing: 2) {
            ForEach(shown, id: \.manifest.id) { entry in
                cell(entry) {
                    GalleryListRow(
                        entry: entry, covers: tabs.covers, isFavorite: isFavorite(entry),
                        role: tabs.role(for: entry.manifest.cloud))
                }
            }
        }
    }

    /// O botão de cada mural, igual na grade e na lista: abrir, menu de contexto, destaque do teclado e pedido de capa.
    private func cell(_ entry: BoardLibraryEntry, @ViewBuilder content: () -> some View) -> some View {
        let id = entry.manifest.id
        let isSelected = selection == id
        return Button {
            selection = id
            open(entry)
        } label: {
            content()
                .padding(layout == .grid ? 8 : 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isSelected ? AnyShapeStyle(.fill.secondary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
                .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        // O teclado fica na galeria inteira (setas e Return), não em cada botão.
        .focusable(false)
        .contextMenu {
            BoardEntryMenu(
                entry: entry, role: tabs.role(for: entry.manifest.cloud), organization: tabs.organization,
                onOpen: { open(entry) },
                onRename: tabs.canRename(entry) ? { tabs.requestRename(entry) } : nil,
                onDelete: { Task { await tabs.requestDelete(entry.route, name: entry.manifest.name) } },
                onRemoveFromICloud: { Task { await tabs.requestRemoveFromICloud(entry.route, name: entry.manifest.name) } },
                onNewFolder: { folderSheetBoard = id })
        }
        .newFolderSheet(
            isPresented: Binding(get: { folderSheetBoard == id }, set: { if !$0 { folderSheetBoard = nil } }),
            boardID: id, organization: tabs.organization
        )
        .onAppear {
            cells.appeared(id)
            cells.schedule { requestCovers() }
        }
        .onDisappear {
            cells.disappeared(id)
            cells.schedule { requestCovers() }
        }
        .accessibilityLabel(entry.manifest.name)
        .accessibilityValue(spokenValue(of: entry))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("gallery-board-\(id.rawValue.uuidString)")
    }

    @ViewBuilder
    private func emptyState(shown: [BoardLibraryEntry], isSearching: Bool) -> some View {
        if let error {
            ContentUnavailableView {
                Label("Não foi possível ler os murais", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Tentar novamente") { Task { await refresh() } }
            }
        } else if isLoaded, entries.isEmpty, unreadable.isEmpty {
            ContentUnavailableView {
                Label("Nenhum mural", systemImage: "rectangle.on.rectangle")
            } description: {
                Text("Crie um mural para começar a juntar fotos, notas, links e músicas.")
            } actions: {
                Button("Novo mural") { tabs.requestNewBoard() }
                    .accessibilityIdentifier("gallery-new-board")
            }
        } else if isLoaded, shown.isEmpty, !entries.isEmpty {
            // Sem nenhum mural legível, quem fala é o aviso de ilegíveis; o vazio de filtro não vale.
            if !isSearching {
                ContentUnavailableView {
                    Label("Nenhum mural aqui", systemImage: "rectangle.on.rectangle")
                } description: {
                    Text("Arraste murais da barra lateral para uma pasta, ou favorite um mural pelo coração.")
                }
            } else {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }

    // MARK: Ações

    private func open(_ entry: BoardLibraryEntry) {
        tabs.open(entry.route, title: entry.manifest.name)
        tabs.focusBoard()
    }

    private func move(_ direction: GalleryFilter.Direction, in shown: [BoardLibraryEntry]) -> KeyPress.Result {
        let columns = layout == .grid ? gridColumns : 1
        let current = selection.flatMap { id in shown.firstIndex { $0.manifest.id == id } }
        guard let next = GalleryFilter.index(after: current, moving: direction, count: shown.count, columns: columns) else {
            return .ignored
        }
        selection = shown[next].manifest.id
        return .handled
    }

    private func refresh() async {
        do {
            let report = try await tabs.registry.library.listReport()
            entries = report.entries
            unreadable = report.unreadable
            error = nil
        } catch let loadError {
            error = ErrorMessage.message(for: loadError)
        }
        isLoaded = true
    }

    /// Poucos murais: todas as capas, na ordem da galeria. Muitos: só as das células na tela, para não desenhar (nem guardar
    /// na memória) capas que ninguém está vendo.
    private func requestCovers() {
        guard let covers = tabs.covers else { return }
        covers.request(
            CoverRequestPlan.entries(shown: latestShown.entries, visible: cells.visible, eagerLimit: Self.eagerCoverLimit),
            from: .gallery)
    }

    /// A data, o iCloud e, se for o caso, "Favorito": o coração é só um símbolo.
    private func spokenValue(of entry: BoardLibraryEntry) -> String {
        let value = SidebarMuralRow.spokenValue(updatedAt: entry.manifest.updatedAt, role: tabs.role(for: entry.manifest.cloud))
        return isFavorite(entry)
            ? String(localized: "\(value), Favorito", comment: "Valor de acessibilidade: última mudança e estado favorito do mural")
            : value
    }

    private func isFavorite(_ entry: BoardLibraryEntry) -> Bool {
        tabs.organization?.isFavorite(entry.manifest.id) ?? false
    }
}

/// A lista mostrada pela galeria, guardada fora da observação para os pedidos de capa com atraso lerem a mais recente.
@MainActor
private final class ShownBoards {
    var entries: [BoardLibraryEntry] = []
}

/// A capa de um mural em qualquer tamanho: a imagem, ou o fundo do mural com o símbolo enquanto ela não chega.
struct BoardCoverThumbnail: View {
    let entry: BoardLibraryEntry
    let cover: CGImage?
    var cornerRadius: CGFloat = 8

    var body: some View {
        Group {
            if let cover {
                Image(decorative: cover, scale: 2)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ThemeFill(\.canvas, in: Rectangle())
                    .overlay {
                        Image(systemName: entry.route.isDraft ? "doc.badge.clock" : "rectangle.on.rectangle")
                            .foregroundStyle(.tint)
                    }
            }
        }
        .clipShape(.rect(cornerRadius: cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(.quaternary))
        .accessibilityHidden(true)
    }
}

/// Uma célula da grade: capa 8:5, nome, data relativa e o coração dos favoritos.
private struct GalleryGridCell: View {
    let entry: BoardLibraryEntry
    /// O serviço, e não a imagem: a capa é lida aqui, no corpo da célula, para uma capa nova refazer só esta célula e não a
    /// galeria inteira.
    let covers: BoardCoverService?
    let isFavorite: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(BoardCoverView.size.width / BoardCoverView.size.height, contentMode: .fit)
                .overlay { BoardCoverThumbnail(entry: entry, cover: covers?.images[entry.manifest.id], cornerRadius: 10) }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.manifest.name)
                        .font(.headline)
                        .lineLimit(1)
                    Text(entry.manifest.updatedAt, format: .relative(presentation: .named))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if isFavorite { FavoriteMark() }
            }
        }
    }
}

/// Uma linha da lista: capa pequena, nome, data, selo do iCloud e o coração.
private struct GalleryListRow: View {
    let entry: BoardLibraryEntry
    /// Ver `GalleryGridCell.covers`.
    let covers: BoardCoverService?
    let isFavorite: Bool
    let role: BoardCloudInfo.Database?

    var body: some View {
        HStack(spacing: 10) {
            BoardCoverThumbnail(entry: entry, cover: covers?.images[entry.manifest.id], cornerRadius: 5)
                .frame(width: BoardGalleryView.listCoverSize.width, height: BoardGalleryView.listCoverSize.height)
            Text(entry.manifest.name)
                .lineLimit(1)
            Spacer(minLength: 8)
            if isFavorite { FavoriteMark() }
            switch role {
            case .shared:
                Image(systemName: "person.2").foregroundStyle(.secondary).help("Compartilhado pelo iCloud")
            case .private:
                Image(systemName: "icloud").foregroundStyle(.secondary).help("No iCloud")
            case nil:
                EmptyView()
            }
            Text(entry.manifest.updatedAt, format: .relative(presentation: .named))
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(minWidth: 110, alignment: .trailing)
        }
    }
}

/// O coração vermelho de um mural favorito; a palavra vai ao VoiceOver pelo valor da célula.
private struct FavoriteMark: View {
    var body: some View {
        Image(systemName: "heart.fill")
            .font(.caption)
            .foregroundStyle(TagColor.red.color)
            .help("Favorito")
            .accessibilityLabel("Favorito")
    }
}
