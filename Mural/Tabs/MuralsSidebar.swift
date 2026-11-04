import AppKit
import MuralKit
import SwiftUI

/// Barra lateral com todos os murais, aberta pelo botão ao lado dos semáforos (o da barra lateral do
/// Safari). Clicar num mural abre a aba dele, ou vai para ela se já estiver aberta.
///
/// Em cima, a busca; no meio, os murais em seções (`SidebarSections`), cada um com a capa em miniatura; embaixo, a
/// música, se o miniplayer foi levado para cá, a contagem e os botões de Ajustes e de Sair. Novo mural fica só no "+" da
/// barra de ferramentas (e no ⌘N), para não haver três caminhos para a mesma ação.
struct MuralsSidebar: View {
    static let width: CGFloat = 240

    let tabs: MuralTabs
    var playback: MusicPlayback = .shared
    var sidebarStore: NowPlayingSidebarStore = .shared

    @State private var isShowingUnreadable = false
    /// A pasta de murais sendo renomeada e o nome em edição.
    @State private var renamingFolder: BoardFolder?
    @State private var folderNameDraft = ""
    /// A pasta à espera da confirmação para ser apagada.
    @State private var deletingFolder: BoardFolder?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openSettings) private var openSettings

    /// A lista lida da biblioteca fica em `MuralTabs`: esta view é destruída ao esconder a barra e não pode perdê-la.
    private var library: SidebarLibrary { tabs.sidebarLibrary }
    private var entries: [BoardLibraryEntry] { library.entries }
    private var unreadable: [BoardLibraryIssue] { library.unreadable }
    private var error: String? { library.error }
    private var isLoaded: Bool { library.isLoaded }

    /// Abre o mural numa aba (ou vai para a dele) e deixa o teclado no mural, para ⌘V e Esc agirem nele.
    private func open(_ entry: BoardLibraryEntry) {
        tabs.open(entry.route, title: entry.manifest.name)
        tabs.focusBoard()
    }

    var body: some View {
        let organization = tabs.organization
        let query = tabs.libraryQuery
        let sections = SidebarSections(
            entries: entries, openRoutes: tabs.tabs.map(\.route), query: query,
            organization: organization?.organization ?? .empty
        ).sections
        // Botões, e não uma `List` com seleção: a lista ficaria com o teclado a cada clique e o ⌘V
        // deixaria de chegar ao mural aberto.
        Group {
            switch tabs.sidebarMode {
            case .murals:
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(sections) { section in
                            header(for: section)
                                .padding(.top, section.id == sections.first?.id ? 0 : 10)
                            // Recolhida, só o cabeçalho; a busca nunca recolhe (`SidebarSections` não marca os resultados).
                            ForEach(section.isCollapsed ? [] : section.entries.map { SidebarRow(section: section.id, entry: $0) }) { row in
                                let entry = row.entry
                                let isExpanded = tabs.expandedSidebarRows.contains(entry.manifest.id)
                                SidebarMuralRow(
                                    entry: entry, isSelected: tabs.selected?.route == entry.route,
                                    role: tabs.role(for: entry.manifest.cloud),
                                    cover: tabs.covers?.images[entry.manifest.id],
                                    organization: organization,
                                    isExpanded: isExpanded,
                                    liveSummary: isExpanded ? liveSummary(of: entry) : nil,
                                    loadSummary: { await tabs.summaries.summary(for: entry, tabs: tabs) },
                                    onToggleExpanded: { tabs.toggleSidebarRow(entry.manifest.id) },
                                    action: { open(entry) },
                                    onDelete: { Task { await tabs.requestDelete(entry.route, name: entry.manifest.name) } },
                                    onRemoveFromICloud: {
                                        Task { await tabs.requestRemoveFromICloud(entry.route, name: entry.manifest.name) }
                                    })
                            }
                        }
                        if !unreadable.isEmpty {
                            Button {
                                isShowingUnreadable = true
                            } label: {
                                Label(
                                    unreadable.count == 1
                                        ? "1 mural não pôde ser lido" : "\(unreadable.count) murais não puderam ser lidos",
                                    systemImage: "exclamationmark.triangle")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 12)
                            .help("Ver quais murais não puderam ser lidos")
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                }
                .overlay { emptyState(sections: sections) }
            case .search:
                SearchResultsView()
            case .draw:
                // O painel de desenho só aparece quando a própria base passa de um limiar de altura; embaixo ele fica onde
                // sempre ficou.
                VStack(spacing: 0) {
                    Spacer()
                    InkToolsPanel(tabs: tabs)
                }
            }
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                SidebarModePicker(tabs: tabs)
                if tabs.sidebarMode != .draw { searchField }
            }
        }
        // Uma barra, e não um recuo: com muitos murais a lista passa por baixo, e a seção de música precisa continuar legível.
        .safeAreaBar(edge: .bottom, spacing: 0) { footer }
        .frame(width: Self.width)
        .background {
            // Mais encorpada que o mural, que deixa passar mais o fundo da janela (`SurfaceFill.boardTint`). Começa embaixo da
            // barra da janela, que é uma faixa só sobre a janela inteira (`WindowToolbar`).
            SidebarFill().ignoresSafeArea(edges: .bottom)
        }
        .alert("Murais que não puderam ser lidos", isPresented: $isShowingUnreadable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(unreadable.map { "\($0.packageName): \($0.reason)" }.joined(separator: "\n"))
        }
        .sheet(item: $renamingFolder) { folder in
            NameSheet(
                title: "Renomear pasta de murais", placeholder: "Nome da pasta", text: $folderNameDraft,
                actionTitle: "Renomear", onCancel: { renamingFolder = nil },
                onConfirm: {
                    renamingFolder = nil
                    let name = folderNameDraft
                    Task { await tabs.organization?.renameFolder(folder.id, to: name) }
                })
        }
        .confirmationDialog(
            deletingFolder.map { "Apagar a pasta “\($0.name)”?" } ?? "",
            isPresented: Binding(get: { deletingFolder != nil }, set: { if !$0 { deletingFolder = nil } }),
            titleVisibility: .visible,
            presenting: deletingFolder
        ) { folder in
            Button("Apagar Pasta", role: .destructive) {
                Task { await tabs.organization?.deleteFolder(folder.id) }
            }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Os murais da pasta não são apagados: voltam para a lista geral.")
        }
        // Ao reaparecer sem que a biblioteca tenha mudado, a lista guardada vale: nada de reler nem de pedir as capas de novo.
        .task(id: tabs.libraryRevision) {
            await library.refreshIfNeeded(revision: tabs.libraryRevision, tabs: tabs)
            await refreshSearchIfNeeded()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await refresh() }
        }
        // O índice de conteúdo é preguiçoso: só é construído ao entrar no modo Buscar.
        .onChange(of: tabs.sidebarMode) { _, mode in
            guard mode == .search else { return }
            Task { await tabs.search?.refresh(entries: entries, tabs: tabs) }
        }
    }

    /// O cabeçalho da seção, com as ações de pasta quando ela é uma pasta de murais.
    private func header(for section: SidebarSections.Section) -> some View {
        SidebarSectionHeader(
            section: section,
            onToggleCollapsed: { toggleCollapsed(section) },
            isFilterSelected: GalleryFilter(section: section.kind).map { filter in
                tabs.galleryFilter == filter && (tabs.showsGallery || tabs.tabs.isEmpty)
            } ?? false,
            onSelect: {
                // Abertos, favoritos e pastas filtram a galeria; as outras seções só recolhem.
                if let filter = GalleryFilter(section: section.kind) {
                    tabs.toggleGalleryFilter(filter)
                } else if section.kind != .results {
                    toggleCollapsed(section)
                }
                // "Resultados" da busca não recolhe: gravaria "results" em `collapsedSections` e esconderia os resultados da
                // próxima busca.
            },
            onRenameFolder: {
                guard case .folder(let folder) = section.kind else { return }
                folderNameDraft = folder.name
                renamingFolder = folder
            },
            onRecolorFolder: { color in
                guard case .folder(let folder) = section.kind else { return }
                Task { await tabs.organization?.recolorFolder(folder.id, to: color) }
            },
            onDeleteFolder: {
                guard case .folder(let folder) = section.kind else { return }
                deletingFolder = folder
            },
            onDropBoard: { boardID in
                guard case .folder(let folder) = section.kind,
                    entries.contains(where: { $0.manifest.id == boardID }),
                    let organization = tabs.organization, organization.isLoaded, !organization.isReadOnly
                else { return }
                Task { await organization.move(board: boardID, to: folder.id) }
            })
    }

    /// O resumo do mural aberto numa aba, do modelo vivo: acompanha as edições sem esperar a gravação.
    private func liveSummary(of entry: BoardLibraryEntry) -> BoardSummary? {
        tabs.tab(for: entry.manifest.id)?.session.model.map { BoardSummary.make(from: $0.board) }
    }

    /// Grava o recolhimento no índice (ele volta ao reabrir o app). Com o índice só para leitura, nada muda.
    private func toggleCollapsed(_ section: SidebarSections.Section) {
        guard let organization = tabs.organization, organization.isLoaded, !organization.isReadOnly else { return }
        Task { await organization.setSection(section.id, collapsed: !section.isCollapsed) }
    }

    /// A busca.
    private var searchField: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField(tabs.sidebarMode.searchPrompt, text: Bindable(tabs).libraryQuery)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("sidebar-search")
                if !tabs.libraryQuery.isEmpty {
                    Button("Limpar busca", systemImage: "xmark.circle.fill") { tabs.libraryQuery = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sidebar-search-clear")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.fill.quaternary, in: .capsule)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 8)
    }

    /// A música, se o miniplayer foi levado para cá, o painel de desenho (`InkToolsPanel`), a contagem e os botões de Ajustes e
    /// de Sair. Sair fica aqui pelo mesmo motivo de `GeneralSettingsView`: sem janela aberta o Mural some do Dock, e o ícone da
    /// barra de menus é o único outro caminho.
    private var footer: some View {
        VStack(spacing: 0) {
            SidebarNowPlaying(tabs: tabs, playback: playback, store: sidebarStore)
            // No modo Desenhar o painel já está no corpo.
            if tabs.sidebarMode != .draw { InkToolsPanel(tabs: tabs) }
            HStack(spacing: 14) {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Ajustes", systemImage: "gearshape") { openSettings() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Ajustes do Mural (⌘,)")
                    .accessibilityIdentifier("sidebar-settings")
                Button("Sair do Mural", systemImage: "rectangle.portrait.and.arrow.right") {
                    NSApplication.shared.terminate(nil)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Sair do Mural (⌘Q)")
                .accessibilityIdentifier("sidebar-quit")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    /// "12 murais · 3 no iCloud".
    private var summary: String {
        let count = entries.count
        let cloud = entries.filter { $0.manifest.cloud != nil }.count
        let boards = count == 1 ? "1 mural" : "\(count) murais"
        return cloud == 0 ? boards : "\(boards) · \(cloud) no iCloud"
    }

    @ViewBuilder
    private func emptyState(sections: [SidebarSections.Section]) -> some View {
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
                Label {
                    Text("Nenhum mural salvo")
                } icon: {
                    Image(systemName: "rectangle.on.rectangle")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)
                }
            }
        } else if sections.isEmpty, !tabs.libraryQuery.isEmpty {
            ContentUnavailableView {
                Label("Nenhum mural com esse nome", systemImage: "magnifyingglass")
            } description: {
                Text("Nada na lista corresponde a “\(tabs.libraryQuery)”.")
            } actions: {
                Button("Buscar no conteúdo") { tabs.sidebarMode = .search }
                    .accessibilityIdentifier("sidebar-search-content")
            }
        }
    }

    /// Relê sem conferir a revisão: o app voltou a ficar ativo ou a pessoa pediu "Tentar novamente".
    private func refresh() async {
        await library.refresh(revision: tabs.libraryRevision, tabs: tabs)
        await refreshSearchIfNeeded()
    }

    /// O índice da busca só acompanha a lista no modo Buscar; ele mesmo compara a revisão de cada mural e relê só o que mudou.
    private func refreshSearchIfNeeded() async {
        guard tabs.sidebarMode == .search else { return }
        await tabs.search?.refresh(entries: entries, tabs: tabs)
    }
}

/// Uma linha da lista, identificada pela seção e pelo mural. O mesmo mural pode aparecer em duas seções (aberto ou favorito e
/// também na pasta dele): só com a rota como identidade, a `LazyVStack` via duas linhas iguais e deixava a segunda em branco.
private struct SidebarRow: Identifiable {
    let section: String
    let entry: BoardLibraryEntry

    var id: String { "\(section)|\(entry.manifest.id.rawValue.uuidString)" }
}

extension BoardRoute {
    /// O rascunho de exemplo (aparece com outro ícone na lista).
    var isDraft: Bool {
        if case .welcomeDraft = self { return true }
        return false
    }
}

/// A seção "Tocando agora" com os divisores: aparece quando o miniplayer foi levado para a barra lateral e há música; senão,
/// não desenha nada. Numa view à parte, para que só ela releia o tocador a cada faixa, e não a lista de murais.
private struct SidebarNowPlaying: View {
    let tabs: MuralTabs
    let playback: MusicPlayback
    let store: NowPlayingSidebarStore

    var body: some View {
        if store.isInSidebar, let summary = playback.summary(in: tabs) {
            Divider()
            NowPlayingSidebarSection(
                summary: summary,
                actions: playback.nowPlayingActions(
                    openSource: { tabs.showBoard(summary.route, title: summary.boardTitle) }),
                returnToMiniPlayer: { store.isInSidebar = false })
            Divider()
        }
    }
}
