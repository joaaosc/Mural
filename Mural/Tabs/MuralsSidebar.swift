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
    private enum FolderSheet: Identifiable {
        case creating(BoardID)
        case editing(BoardFolder)

        var id: String {
            switch self {
            case .creating(let id): "create-\(id.rawValue.uuidString)"
            case .editing(let folder): "edit-\(folder.id.uuidString)"
            }
        }
    }

    static let width = SidebarEdgeMetrics.sidebarExtent

    let tabs: MuralTabs
    var playback: MusicPlayback = .shared
    var sidebarStore: NowPlayingSidebarStore = .shared

    @State private var isShowingUnreadable = false
    /// O foco do campo de busca: com ele e o campo vazio a barra mostra as sugestões; ele também dispara a montagem do índice.
    /// Se o campo de busca tem o teclado; quem guarda o foco de verdade é o próprio campo (`SearchFieldView`).
    @State private var isSearchFocused = false
    /// A posição da lista: ao focar o campo ela volta ao topo, onde as sugestões nascem.
    @State private var listScroll = ScrollPosition(edge: .top)
    /// A pasta de murais aberta na folha de edição (nome, cor e ícone).
    @State private var folderSheet: FolderSheet?
    /// A pasta à espera da confirmação para ser apagada.
    @State private var deletingFolder: BoardFolder?
    /// A folha de apoio voluntário ao desenvolvedor, aberta pelo botão do rodapé ao lado dos Ajustes.
    @State private var isShowingTipSheet = false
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
        let sections = SidebarSections(
            entries: entries, openRoutes: tabs.tabs.map(\.route), query: "",
            organization: organization?.organization ?? .empty
        ).sections
        // Botões, e não uma `List` com seleção: a lista ficaria com o teclado a cada clique e o ⌘V
        // deixaria de chegar ao mural aberto.
        // Um contêiner de verdade, e não um `Group`: os modificadores de um `Group` valem para cada filho, e a barra de cima
        // (com o campo de busca) seria montada de novo a cada troca entre a lista e os resultados, levando o foco embora.
        ZStack(alignment: .top) {
            switch tabs.sidebarMode {
            case .murals:
                // Com texto ou fichas, os resultados ocupam o lugar da lista. Sem eles a lista fica sempre montada, e com o campo em
                // foco as sugestões entram no alto dela: o Tab que sai do campo precisa achar a lista na árvore, senão pula para o rodapé.
                if let search = tabs.search, search.isActive {
                    SearchResultsView(search: search, entries: entries, isFieldFocused: isSearchFocused)
                } else {
                    muralList(sections: sections)
                }
            case .draw:
                // O painel começa no topo, logo abaixo do seletor de modo, e rola quando a janela é baixa.
                InkToolsPanel(tabs: tabs)
            }
        }
        // Os dois blocos fixos ficam direto sobre o vidro da lista, que é um só de cima a baixo e refrata o mural também ali. As
        // linhas que rolam por baixo deles se dissolvem (`dissolvesUnderFixedBars`, nas rolagens), em vez de passar nítidas atrás do
        // seletor, da busca e da contagem.
        .safeAreaBar(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                SidebarModePicker(tabs: tabs)
                if tabs.sidebarMode == .murals, let search = tabs.search {
                    SearchFieldView(search: search, isFocused: $isSearchFocused)
                }
            }
            // No modo Desenhar o bloco é só o seletor, sem a folga de baixo que o campo de busca já traz: a mesma folga mantém o
            // fim do esmaecimento das linhas no mesmo lugar nos dois modos.
            .padding(.bottom, tabs.sidebarMode != .murals ? 8 : 0)
        }
        // Uma barra, e não um recuo: com muitos murais a lista passa por baixo, e a seção de música precisa continuar legível.
        .safeAreaBar(edge: .bottom, spacing: 0) {
            footer
        }
        .frame(width: Self.width)
        // Uma seção de foco: o Tab que sai do campo de busca segue para as linhas da barra, e não para o vizinho mais perto. Sem
        // ela, com as sugestões abertas entre o campo e as linhas, o Tab pulava a lista inteira e caía na galeria ao lado (medido
        // em 27/11 na janela real, sem leitor de tela: 12 paradas por volta, 0 na lista; com a seção, 17 e 5 — seta, cabeçalho e
        // três linhas). O vão é que importa: um bloco só de texto da mesma altura também tirava a lista, e levar as sugestões
        // para o bloco fixo de cima não bastava. Com um leitor de tela ligado o defeito não aparecia.
        .focusSection()
        // O vidro vai de cima a baixo da janela, por baixo da barra dela e dos semáforos; o conteúdo da lista começa abaixo da barra.
        .background {
            SidebarGlass()
                .ignoresSafeArea(edges: .vertical)
        }
        // A área inteira da lista recebe o clique, também onde não há botão: o mural que passa por baixo dela não.
        .contentShape(.rect)
        .alert(UnreadableNotice.title(for: unreadable), isPresented: $isShowingUnreadable) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(
                unreadable.map { issue in
                    String(localized: "\(issue.packageName): \(issue.reason)", comment: "Uma linha da lista de erros de murais ilegíveis")
                }.joined(separator: "\n"))
        }
        .sheet(item: $folderSheet) { request in
            switch request {
            case .editing(let folder):
                FolderEditorSheet(
                    title: "Editar Pasta", actionTitle: "Salvar",
                    name: folder.name, color: folder.color, icon: folder.icon,
                    onCancel: { folderSheet = nil },
                    onConfirm: { name, color, icon in
                        folderSheet = nil
                        Task { await tabs.organization?.editFolder(folder.id, name: name, color: color, icon: icon) }
                    })
            case .creating(let boardID):
                FolderEditorSheet(moving: boardID, organization: tabs.organization) { folderSheet = nil }
            }
        }
        .sheet(isPresented: $isShowingTipSheet) {
            DeveloperTipSheet()
        }
        .confirmationDialog(
            deletingFolder.map {
                String(localized: "Apagar a pasta “\($0.name)”?", comment: "Confirmação para apagar uma pasta de murais")
            } ?? "",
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
        // O índice de conteúdo é preguiçoso: só é construído quando o campo de busca ganha o foco.
        .onChange(of: isSearchFocused) { _, focused in
            if focused { listScroll.scrollTo(edge: .top) }
            guard focused else { return }
            Task { await tabs.search?.prepareIndex(entries: entries, tabs: tabs) }
        }
        .onDisappear { library.cells.cancel() }
    }

    /// A lista de sempre: os murais em seções, com as sugestões da busca no alto quando o campo está em foco. Com texto ou fichas,
    /// `SearchResultsView` ocupa o lugar dela.
    @ViewBuilder
    private func muralList(sections: [SidebarSections.Section]) -> some View {
        let organization = tabs.organization
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                // As sugestões só existem com o campo em foco; os botões delas não entram no Tab (ver `SearchSuggestionsView`).
                if isSearchFocused, let search = tabs.search {
                    SearchSuggestionsView(search: search)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 12)
                }
                if let organization, organization.showsReadOnlyNotice { SidebarOrganizationNotice(organization: organization) }
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 2) {
                        header(for: section)
                            .padding(.top, section.id == sections.first?.id ? 0 : 10)
                        // Recolhida, só o cabeçalho; a busca nunca recolhe (`SidebarSections` não marca os resultados).
                        ForEach(section.isCollapsed ? [] : section.entries, id: \.manifest.id) { entry in
                            let isExpanded = tabs.isSidebarRowExpanded(entry.manifest.id, section: section.id)
                            SidebarRowWithCover(
                                covers: tabs.covers, id: entry.manifest.id,
                                row: SidebarMuralRow(
                                    entry: entry, isSelected: tabs.selected?.route == entry.route,
                                    role: tabs.role(for: entry.manifest.cloud),
                                    organization: organization,
                                    isExpanded: isExpanded,
                                    liveSummary: isExpanded ? liveSummary(of: entry) : nil,
                                    loadSummary: { await tabs.summaries.summary(for: entry, tabs: tabs) },
                                    onToggleExpanded: { tabs.toggleSidebarRow(entry.manifest.id, section: section.id) },
                                    action: { open(entry) },
                                    onRename: tabs.canRename(entry) ? { tabs.requestRename(entry) } : nil,
                                    onDelete: { Task { await tabs.requestDelete(entry.route, name: entry.manifest.name) } },
                                    onRemoveFromICloud: {
                                        Task { await tabs.requestRemoveFromICloud(entry.route, name: entry.manifest.name) }
                                    },
                                    onNewFolder: { folderSheet = .creating(entry.manifest.id) })
                            )
                            // Só as capas das linhas na tela ficam pedidas ao serviço (ver `CoverRequestPlan`).
                            .onAppear {
                                library.cells.appeared(entry.manifest.id)
                                library.cells.schedule { library.requestCovers(tabs: tabs) }
                            }
                            .onDisappear {
                                library.cells.disappeared(entry.manifest.id)
                                library.cells.schedule { library.requestCovers(tabs: tabs) }
                            }
                        }
                    }
                }
                if !unreadable.isEmpty {
                    Button {
                        isShowingUnreadable = true
                    } label: {
                        Label(UnreadableNotice.title(for: unreadable), systemImage: "exclamationmark.triangle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 12)
                    .help("Ver quais murais não puderam ser lidos")
                }
            }
            .padding(.horizontal, 10)
            // Folga que mantém a primeira e a última linha inteiras no repouso: o esmaecimento ocupa a rampa junto de cada bloco.
            .padding(.top, ScrollDissolve.restingTopInset)
            .padding(.bottom, ScrollDissolve.restingBottomInset)
        }
        .scrollPosition($listScroll)
        .dissolvesUnderFixedBars()
        .overlay { emptyState(sections: sections) }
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
                folderSheet = .editing(folder)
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

    /// A música, se o miniplayer foi levado para cá, a contagem e os botões de apoio ao desenvolvedor, Ajustes e
    /// Sair. Sair fica aqui pelo mesmo motivo de `GeneralSettingsView`: sem janela aberta o Buvard some do Dock, e o ícone da
    /// barra de menus é o único outro caminho.
    private var footer: some View {
        VStack(spacing: 0) {
            SidebarNowPlaying(tabs: tabs, playback: playback, store: sidebarStore)
            HStack(spacing: 12) {
                Text(summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button(
                    String(localized: "Apoiar o Buvard", comment: "Botão na barra lateral para apoiar o desenvolvedor."),
                    systemImage: "heart"
                ) {
                    isShowingTipSheet = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Apoiar o desenvolvedor do Buvard")
                .accessibilityIdentifier("sidebar-tip")
                Button("Ajustes", systemImage: "gearshape") { openSettings() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Ajustes do Buvard (⌘,)")
                    .accessibilityIdentifier("sidebar-settings")
                Button("Sair do Buvard", systemImage: "rectangle.portrait.and.arrow.right") {
                    NSApplication.shared.terminate(nil)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Sair do Buvard (⌘Q)")
                .accessibilityIdentifier("sidebar-quit")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    /// "12 murais · 3 no iCloud".
    private var summary: String {
        let count = entries.count
        let cloud = entries.count { tabs.role(for: $0.manifest.cloud) != nil }
        return cloud == 0
            ? String(localized: "\(count) murais", comment: "Resumo da quantidade de murais na barra lateral")
            : String(
                localized: "\(count) murais · \(cloud) no iCloud",
                comment: "Resumo dos murais e da quantidade no iCloud; primeiro valor: total de murais; segundo: quantos estão no iCloud")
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
        } else if isLoaded, entries.isEmpty, unreadable.isEmpty, !isSearchFocused {
            ContentUnavailableView {
                Label {
                    Text("Nenhum mural salvo")
                } icon: {
                    Image(systemName: "rectangle.on.rectangle")
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)
                }
            }
        }
    }

    /// Relê sem conferir a revisão: o app voltou a ficar ativo ou a pessoa pediu "Tentar novamente".
    private func refresh() async {
        await library.refresh(revision: tabs.libraryRevision, tabs: tabs)
        await refreshSearchIfNeeded()
    }

    /// O índice da busca só acompanha a lista depois de o campo ter ganho o foco ao menos uma vez; ele mesmo compara a revisão
    /// de cada mural e relê só o que mudou.
    private func refreshSearchIfNeeded() async {
        await tabs.search?.refreshIfStarted(entries: entries, tabs: tabs)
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

/// A linha da barra com a capa lida aqui, no corpo desta view: uma capa nova refaz só esta linha, não a lista inteira (o
/// corpo da lista não lê `BoardCoverService.images`).
private struct SidebarRowWithCover: View {
    let covers: BoardCoverService?
    let id: BoardID
    let row: SidebarMuralRow

    var body: some View {
        var row = row
        row.cover = covers?[id]
        return row
    }
}
