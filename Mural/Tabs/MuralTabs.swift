import AppKit
import Foundation
import MuralKit
import Observation

#if DEBUG
import MuralSync
#endif

/// Uma aba da janela: um mural aberto e a sessão que o apresenta.
struct BoardTab: Identifiable {
    let id: UUID
    let session: BoardWindowSession
    /// Nome conhecido antes de o mural carregar (lista de murais ou aba restaurada).
    var placeholderTitle: String?

    var route: BoardRoute { session.route }
    var boardID: BoardID { session.boardID }

    /// O nome do mural; enquanto ele carrega, o nome que já se sabia.
    @MainActor var title: String {
        session.model != nil ? session.title : (placeholderTitle ?? session.title)
    }
}

/// Pedidos que a janela atende com uma folha ou um painel do sistema.
enum MuralWindowRequest: Equatable, Sendable {
    case newBoard
    /// Pede o nome de uma pasta de murais nova (barra de ferramentas e Arquivo › Nova Pasta de Murais…).
    case newBoardFolder
    case openPackage
    #if DEBUG
    /// Abre o popover do botão Compartilhar para o mural da aba (Arquivo › Compartilhar…).
    case share(BoardRoute)
    #endif
    /// Abre a folha do tutorial (menu Ajuda).
    case tutorial
}

/// Mural a renomear: a folha de nome da janela parte do nome de agora.
struct BoardRenameRequest: Identifiable, Equatable, Sendable {
    let id: BoardID
    let name: String
}

/// Pedido de excluir um mural, à espera da confirmação na janela.
struct BoardDeletionRequest: Identifiable, Equatable, Sendable {
    /// O que a confirmação faz, conforme o papel da pessoa no mural (o `cloud` do manifesto).
    enum Kind: Equatable, Sendable {
        /// Mural só deste Mac (ou o rascunho de exemplo): vai para o Lixo.
        case local
        #if DEBUG
        /// Mural do dono no iCloud: sai do iCloud e de todos os Macs dele. `participants` são os convidados que já aceitaram.
        case everywhere(participants: Int, publicLink: Bool = false)
        /// Mural recebido por convite: a pessoa sai dele, e quem compartilhou continua com o mural.
        case leave
        /// Mural do dono no iCloud que fica só neste Mac (não é uma exclusão, mas passa pela mesma confirmação).
        case removeFromICloud(participants: Int, publicLink: Bool = false)
        #endif
    }

    let route: BoardRoute
    let name: String
    var kind: Kind = .local

    var id: BoardRoute { route }
    var isDraft: Bool { route.isDraft }

    /// O rótulo do item de menu que pede a exclusão, conforme o papel da pessoa no mural (`MuralTabs.role(for:)`).
    static func menuTitle(role: BoardCloudInfo.Database?) -> String {
        #if DEBUG
        if role == .shared {
            return String(localized: "Sair do Mural Compartilhado…", comment: "Ação de menu para sair de um mural compartilhado")
        }
        #endif
        return String(localized: "Apagar Mural…", comment: "Ação de menu para apagar um mural")
    }

    /// O título do diálogo de confirmação.
    var title: String {
        switch kind {
        case .local: String(localized: "Apagar “\(name)”?", comment: "Confirmação para apagar um mural deste Mac")
        #if DEBUG
        case .everywhere:
            String(localized: "Apagar “\(name)” em todos os seus Macs?", comment: "Confirmação para apagar um mural do iCloud")
        case .leave: String(localized: "Sair de “\(name)”?", comment: "Confirmação para sair de um mural compartilhado")
        case .removeFromICloud: String(localized: "Tirar “\(name)” do iCloud?", comment: "Confirmação para tirar um mural do iCloud")
        #endif
        }
    }

    /// A mensagem do diálogo de confirmação.
    var message: String {
        switch kind {
        case .local:
            isDraft
                ? String(
                    localized: "O rascunho de exemplo será descartado e não poderá ser recuperado.",
                    comment: "Confirmação para descartar o rascunho de exemplo")
                : String(
                    localized: "O mural e os arquivos guardados nele vão para o Lixo do Mac.",
                    comment: "Confirmação para apagar um mural local")
        #if DEBUG
        case .everywhere(let participants, let publicLink):
            Self.everywhereMessage(participants: participants, publicLink: publicLink)
        case .leave:
            String(
                localized: "O mural sai deste Mac e você deixa de recebê-lo. Quem compartilhou continua com ele.",
                comment: "Confirmação para sair de um mural compartilhado")
        case .removeFromICloud(let participants, let publicLink):
            Self.removeFromICloudMessage(participants: participants, publicLink: publicLink)
        #endif
        }
    }

    #if DEBUG
    /// Explica quem perde o acesso, com frases completas para cada combinação de convidados e link público.
    private static func everywhereMessage(participants: Int, publicLink: Bool) -> String {
        guard participants > 0 else {
            return publicLink
                ? String(
                    localized: "O mural sai do iCloud e de todos os seus Macs. quem tem o link perde o acesso.",
                    comment: "Apagar do iCloud sem convidados, mas com link público")
                : String(
                    localized: "O mural sai do iCloud e de todos os seus Macs.", comment: "Apagar do iCloud sem convidados nem link público"
                )
        }
        return publicLink
            ? String(
                localized: "O mural sai do iCloud e de todos os seus Macs. \(participants) pessoas e quem tem o link perdem o acesso.",
                comment: "Apagar do iCloud com convidados e link público")
            : String(
                localized: "O mural sai do iCloud e de todos os seus Macs. \(participants) pessoas perdem o acesso.",
                comment: "Apagar do iCloud com convidados")
    }

    /// A cópia local continua disponível; o restante varia conforme convidados e link público.
    private static func removeFromICloudMessage(participants: Int, publicLink: Bool) -> String {
        if participants > 0 {
            return publicLink
                ? String(
                    localized:
                        "O mural continua neste Mac, mas sai dos seus outros Macs e as pessoas convidadas e quem tem o link perdem o acesso.",
                    comment: "Tirar do iCloud com pessoas convidadas e link público")
                : String(
                    localized: "O mural continua neste Mac, mas sai dos seus outros Macs e as pessoas convidadas perdem o acesso.",
                    comment: "Tirar do iCloud com pessoas convidadas")
        }
        return publicLink
            ? String(
                localized: "O mural continua neste Mac, mas sai dos seus outros Macs e quem tem o link perde o acesso.",
                comment: "Tirar do iCloud sem convidados, mas com link público")
            : String(
                localized: "O mural continua neste Mac, mas sai dos seus outros Macs.",
                comment: "Tirar do iCloud sem convidados nem link público")
    }
    #endif

    /// O texto do botão que confirma.
    var confirmTitle: String {
        switch kind {
        case .local:
            isDraft
                ? String(localized: "Descartar", comment: "Confirmação para descartar um rascunho")
                : String(localized: "Mover para o Lixo", comment: "Confirmação para apagar um mural local")
        #if DEBUG
        case .everywhere: String(localized: "Apagar", comment: "Confirmação para apagar um mural do iCloud")
        case .leave: String(localized: "Sair", comment: "Confirmação para sair de um mural compartilhado")
        case .removeFromICloud: String(localized: "Tirar do iCloud", comment: "Confirmação para tirar um mural do iCloud")
        #endif
        }
    }

    /// O botão que confirma é destrutivo: o mural sai deste Mac ou some do iCloud para todos. Tirar do iCloud mantém o mural aqui.
    var isDestructive: Bool {
        #if DEBUG
        if case .removeFromICloud = kind { return false }
        #endif
        return true
    }

    /// O título do alerta se a confirmação falhar.
    var failureTitle: String {
        switch kind {
        case .local: String(localized: "Não foi possível apagar o mural", comment: "Título de erro ao apagar um mural")
        #if DEBUG
        case .everywhere: String(localized: "Não foi possível apagar o mural", comment: "Título de erro ao apagar um mural")
        case .leave: String(localized: "Não foi possível sair do mural", comment: "Título de erro ao sair de um mural compartilhado")
        case .removeFromICloud:
            String(localized: "Não foi possível tirar o mural do iCloud", comment: "Título de erro ao tirar um mural do iCloud")
        #endif
        }
    }
}

/// As abas abertas e o que se lembra delas entre aberturas do app.
struct MuralTabsSnapshot: Codable, Equatable, Sendable {
    struct Entry: Codable, Equatable, Sendable {
        var route: BoardRoute
        var title: String
    }

    var entries: [Entry]
    var selectedIndex: Int?

    /// Texto guardado pela janela (`@SceneStorage`); vazio ou ilegível vira `nil`.
    init?(storage: String) {
        guard let data = storage.data(using: .utf8),
            let decoded = try? JSONDecoder().decode(Self.self, from: data)
        else { return nil }
        self = decoded
    }

    init(entries: [Entry], selectedIndex: Int?) {
        self.entries = entries
        self.selectedIndex = selectedIndex
    }

    var storage: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// As abas da janela do Buvard, como no Safari: uma aba por mural aberto, e um mural em uma aba só.
///
/// Vive no app, não numa view: os menus (⌘N, ⌘W, ⌃⇥) e o Dock agem sobre ela mesmo sem janela. As abas
/// que saem da frente continuam carregadas; trocar de aba pausa a apresentação de uma e retoma a da
/// outra, sem reler o disco.
@MainActor
@Observable
final class MuralTabs {
    let registry: BoardSessionRegistry

    private(set) var tabs: [BoardTab] = []
    private(set) var selectedID: UUID?
    /// Barra lateral com todos os murais; sem abas, ela fica aberta.
    var isSidebarVisible = false
    /// A janela é larga o bastante para a barra ao lado de um mural de largura mínima; quem mede é a janela.
    var windowFitsSidebar = true
    /// Sem abas a barra aparece mesmo em janela estreita; com abas, só quando cabe.
    var canToggleSidebar: Bool { tabs.isEmpty || windowFitsSidebar }
    /// A barra está de fato na tela: desejada e com lugar.
    var isSidebarShown: Bool { isSidebarVisible && canToggleSidebar }
    /// Pedido esperando a janela (que pode ainda não existir).
    var request: MuralWindowRequest?
    /// A fila sobrevive à troca de janela e mantém a intenção de cada origem.
    struct PackageBatch: Identifiable {
        let id = UUID()
        let urls: [URL]
        let allowOpenExisting: Bool
    }
    private var pendingPackages: [PackageBatch] = []
    private(set) var isImportingPackages = false
    var packageNotice: WindowAlert?
    var nextPackageActionID: UUID? {
        isImportingPackages ? nil : packageNotice?.id ?? pendingPackages.first?.id
    }
    /// O popover do Compartilhar (iCloud) aberto, pelo botão da barra ou por Arquivo › Compartilhar…. Fica no modelo porque o
    /// botão vive na barra da janela, em AppKit, fora da hierarquia SwiftUI da janela.
    #if DEBUG
    var isSharePresented = false
    #endif
    /// Mural a excluir, esperando a confirmação na janela.
    var deletionRequest: BoardDeletionRequest?
    /// Mural a renomear, esperando o nome na folha da janela.
    var renameRequest: BoardRenameRequest?
    /// Grava o novo nome de um mural salvo, aberto ou não (`BoardDelivery`, ligado pela raiz do app); `true` se o nome pegou.
    @ObservationIgnored var renameBoard: (@MainActor (BoardID, String) async -> Bool)?
    /// Há um rascunho de exemplo para retomar.
    private(set) var resumeDraftAvailable = false
    /// Muda quando a lista de murais pode ter mudado: a barra lateral relê.
    private(set) var libraryRevision = 0
    /// A galeria de murais ocupa o lugar do mural da aba ativa (botões de grade e lista da barra de ferramentas). Sem abas, a
    /// galeria aparece de qualquer jeito. Ir para uma aba a desliga.
    private(set) var showsGallery = false
    /// Quais murais a galeria mostra: escolhido ao clicar nos cabeçalhos da barra lateral.
    var galleryFilter = GalleryFilter.all
    /// Cada pedido (⌥⌘F) sobe o contador; a barra lateral percebe e põe o foco no campo de busca.
    private(set) var searchFocusRequest = 0
    /// Qual painel a barra lateral mostra; volta a Murais ao abrir o app.
    var sidebarMode: SidebarMode = .murals
    /// Murais com a linha expandida na barra lateral (o resumo por tipo) e a seção onde a pessoa a expandiu: o mesmo mural pode
    /// aparecer em várias seções (Abertos, uma pasta…), e o resumo vale para UMA linha só. Vale enquanto o app está aberto.
    private(set) var expandedSidebarRows: [BoardID: String] = [:]
    /// Os resumos já lidos dos murais fechados.
    @ObservationIgnored let summaries = BoardSummaryCache()
    /// Mostra a barra lateral, passa ao modo Murais e pede o foco no campo de busca.
    func focusSearchField() {
        isSidebarVisible = true
        sidebarMode = .murals
        searchFocusRequest += 1
    }

    /// O último pedido de foco já atendido pelo campo. Com a barra escondida ou no modo Desenhar o campo ainda não existe quando
    /// o pedido chega: ele fica pendente e o campo o atende ao aparecer.
    @ObservationIgnored var handledSearchFocusRequest = 0

    /// A lista de murais da barra lateral, que sobrevive a ela ser escondida e mostrada de novo.
    @ObservationIgnored let sidebarLibrary = SidebarLibrary()
    /// Muda quando o mural da aba ativa deve ficar com o teclado (⌘V, Esc), por exemplo depois de um
    /// clique na barra lateral, que deixa o teclado na lista.
    private(set) var boardFocusRequest = 0

    /// A janela do Buvard. Uma segunda janela que apareça entrega a vez a esta.
    @ObservationIgnored private(set) weak var window: NSWindow?
    /// A barra da janela: os comandos de menu que abrem os popovers dela (tema, informações) passam por aqui.
    @ObservationIgnored weak var windowToolbar: WindowToolbar?
    /// Abre a janela quando não há nenhuma (ação do SwiftUI registrada pelos menus).
    @ObservationIgnored var openMainWindow: (@MainActor () -> Void)?
    /// O tocador do app; os testes trocam.
    @ObservationIgnored var musicPlayback: MusicPlayback = .shared
    /// As capas dos murais, para as miniaturas da barra lateral; `nil` nos testes que não as têm. O serviço é observável
    /// por conta própria, então a barra redesenha quando uma capa chega.
    @ObservationIgnored var covers: BoardCoverService?
    @ObservationIgnored private let makeSession: @MainActor (BoardRoute) -> BoardWindowSession
    /// Uma folha (nome, ⌘V, painel de arquivos, confirmação) está aberta na janela.
    @ObservationIgnored var isShowingSheet: @MainActor () -> Bool = { false }
    @ObservationIgnored var closeWindow: @MainActor () -> Void = {}
    /// Avisa o Dock: `true` com a janela do mural na tela, `false` sem ela (o app fica só na barra de menus).
    @ObservationIgnored var dockPresence: @MainActor (Bool) -> Void = {
        $0 ? DockPresence.windowDidAppear() : DockPresence.noWindow()
    }
    /// Favoritos e pastas de murais; as telas da barra lateral e da barra de ferramentas o usam.
    @ObservationIgnored var organization: LibraryOrganizationModel?
    /// A busca de conteúdo em todos os murais; nil nos testes que não a têm.
    @ObservationIgnored var search: LibrarySearchModel?
    /// O Abrir Rápido (⌘K) da janela; o painel o lê e `presentQuickOpen()` o abre.
    @ObservationIgnored let quickOpen = QuickOpenModel()
    /// Histórico de navegação estilo navegador (Voltar/Avançar entre murais, galeria, pastas e cartões).
    let navigationHistory = NavigationHistory()
    /// Apaga o que o app guarda de um mural fora do pacote dele (as prévias de link).
    @ObservationIgnored var removeBoardCaches: @MainActor (BoardID) -> Void = { boardID in
        try? FileManager.default.removeItem(at: LaunchConfiguration.linkPreviewsDirectory(for: boardID))
    }
    /// O controlador da sincronização com o iCloud; `nil` com ela desligada. Os testes trocam.
    #if DEBUG
    @ObservationIgnored var cloudSync: @MainActor () -> CloudSyncController? = { CloudSyncController.current }
    #endif
    /// Chamado com o mural que a pessoa apagou neste Mac ("Apagar" só daqui ou em todos os Macs), depois de a exclusão terminar sem
    /// erro; nunca ao sair de mural recebido nem ao tirar do iCloud. A cópia do iCloud Drive sai junto. Um ouvinte só.
    @ObservationIgnored var onBoardDeletedByUser: (@MainActor (BoardID) -> Void)?
    /// Chamado quando a lista de murais pode ter mudado (`libraryDidChange`): as cópias do iCloud Drive conferem os nomes. Um ouvinte só.
    @ObservationIgnored var onLibraryChanged: (@MainActor () -> Void)?
    @ObservationIgnored private var loadStarted: Set<UUID> = []

    init(
        registry: BoardSessionRegistry,
        makeSession: (@MainActor (BoardRoute) -> BoardWindowSession)? = nil
    ) {
        self.registry = registry
        self.makeSession = makeSession ?? { BoardWindowSession(route: $0, registry: registry) }
        self.isShowingSheet = { [weak self] in self?.window?.attachedSheet != nil }
        self.closeWindow = { [weak self] in self?.window?.performClose(nil) }
        navigationHistory.syncCurrent(.gallery(.all))
    }

    var selected: BoardTab? {
        tabs.first { $0.id == selectedID }
    }

    /// Tema próprio do mural da aba ativa (nome da paleta), ou `nil` quando ele segue o padrão do app ou não há aba. A
    /// janela o entrega ao `ThemeStore` a cada mudança: trocar de aba, abrir, fechar ou escolher o tema no popover.
    var selectedThemeName: String? {
        selected?.session.themePalette
    }

    /// Há um mural à vista: a aba ativa existe e a galeria não está na frente dele. Com a galeria ligada o mural fica escondido
    /// (suspenso), e os comandos que agem "no mural da aba" (excluir, compartilhar, favorito, informações, desfazer) não podem
    /// valer para algo que a pessoa não está vendo.
    var hasVisibleBoard: Bool {
        selected != nil && !showsGallery
    }

    /// Voltar no histórico da janela (ou subir um nível dentro do mural, quando a aba foi restaurada já dentro de uma pasta/item).
    var canGoBack: Bool {
        !isShowingSheet() && (navigationHistory.canGoBack || (hasVisibleBoard && !(selected?.session.path.isEmpty ?? true)))
    }

    /// Avançar no histórico da janela.
    var canGoForward: Bool {
        !isShowingSheet() && navigationHistory.canGoForward
    }

    /// Volta uma parada no histórico de navegação, como no Safari.
    func goBack() {
        guard !isShowingSheet() else { return }
        if let target = navigationHistory.stepBack() {
            applyNavigationLocation(target)
            return
        }
        if hasVisibleBoard, let session = selected?.session, !session.path.isEmpty {
            navigationHistory.performReplay {
                session.setNavigation(path: Array(session.path.dropLast()), filter: nil)
            }
            navigationHistory.syncCurrent(currentNavigationLocation)
            focusBoard()
        }
    }

    /// Avança uma parada no histórico de navegação, como no Safari.
    func goForward() {
        guard !isShowingSheet(), let target = navigationHistory.stepForward() else { return }
        applyNavigationLocation(target)
    }

    private var currentNavigationLocation: NavigationLocation {
        if tabs.isEmpty || showsGallery {
            return .gallery(galleryFilter)
        }
        if let selected {
            return .board(route: selected.route, path: selected.session.path)
        }
        return .gallery(galleryFilter)
    }

    private func recordCurrentNavigation() {
        navigationHistory.visit(currentNavigationLocation)
    }

    private func applyNavigationLocation(_ location: NavigationLocation) {
        navigationHistory.performReplay {
            switch location {
            case .gallery(let filter):
                galleryFilter = filter
                setGalleryShown(true)
            case .board(let route, let path):
                guard let tab = open(route) else { return }
                tab.session.applyHistoryPath(path)
                focusBoard()
            }
        }
    }

    /// ⌘W: com a galeria na frente de uma aba, fecha a galeria (volta ao mural); senão, fecha a aba ativa.
    func closeGalleryOrSelected() {
        if showsGallery, selected != nil {
            setGalleryShown(false)
        } else {
            closeSelected()
        }
    }

    /// A sessão de uma aba nova. Quando uma gravação muda a data de atualização, a lista da barra lateral e da galeria é relida
    /// (uma vez por gravação, não por tecla).
    private func newSession(for route: BoardRoute) -> BoardWindowSession {
        let session = makeSession(route)
        session.onManifestUpdated = { [weak self] in self?.libraryDidChange() }
        session.onNavigationChanged = { [weak self, weak session] path in
            guard let self, let session, self.selected?.session === session, !self.showsGallery else { return }
            self.navigationHistory.visit(.board(route: session.route, path: path))
        }
        return session
    }

    func tab(for boardID: BoardID) -> BoardTab? {
        tabs.first { $0.boardID == boardID }
    }

    // MARK: Abrir, trocar e fechar

    /// Abre o mural numa aba nova à direita da ativa, ou vai para a aba dele se já estiver aberto.
    @discardableResult
    func open(_ route: BoardRoute, title: String? = nil) -> BoardTab? {
        guard let boardID = Self.boardID(of: route) else { return nil }
        if let existing = tab(for: boardID) {
            select(existing.id)
            return existing
        }
        let tab = BoardTab(id: UUID(), session: newSession(for: route), placeholderTitle: title)
        let index = tabs.firstIndex { $0.id == selectedID }.map { $0 + 1 } ?? tabs.endIndex
        tabs.insert(tab, at: index)
        activate(tab)
        libraryRevision &+= 1
        return tab
    }

    /// Vai para outra aba. Recusado com uma folha aberta: o painel perderia a resposta.
    @discardableResult
    func select(_ id: UUID) -> Bool {
        guard id != selectedID else {
            // Clicar na aba ativa com a galeria na frente volta ao mural dela.
            if showsGallery { setGalleryShown(false) }
            return true
        }
        guard let tab = tabs.first(where: { $0.id == id }), !isShowingSheet() else { return false }
        activate(tab)
        return true
    }

    func selectNext() { selectNeighbor(offset: 1) }
    func selectPrevious() { selectNeighbor(offset: -1) }

    /// Fecha a aba e grava o mural dela; a vizinha da direita (ou da esquerda) assume. Sem abas, fecha a janela.
    func close(_ id: UUID) {
        if id == selectedID, isShowingSheet() { return }
        guard let closing = removeTab(id) else { return }
        // A expansão em "Abertos" some com a aba; a de uma pasta continua, porque a linha segue lá.
        if expandedSidebarRows[closing.boardID] == SidebarSections.openID { expandedSidebarRows[closing.boardID] = nil }
        // Imediata: a sessão fica marcada como "fechando" antes de este método voltar, e reabrir o mural em seguida espera a
        // gravação dela em vez de ler o estado de antes (`BoardWindowSession.loadOnce`).
        Task.immediate { @MainActor in await closing.session.handleWindowWillClose() }
        if tabs.isEmpty {
            closeWindow()
        }
    }

    func closeSelected() {
        if let selectedID {
            close(selectedID)
        } else {
            closeWindow()
        }
    }

    func closeOthers(_ id: UUID) {
        for tab in tabs where tab.id != id {
            close(tab.id)
        }
    }

    /// A janela está fechando: grava e encerra todos os murais abertos.
    func closeAll() async {
        let closing = tabs
        tabs = []
        selectedID = nil
        loadStarted = []
        libraryRevision &+= 1
        // Uma tarefa imediata por mural: cada sessão já sai marcada como "fechando" antes de o método voltar.
        let closes = closing.map { tab in Task.immediate { @MainActor in await tab.session.handleWindowWillClose() } }
        for close in closes { await close.value }
    }

    /// Rascunho promovido a mural salvo: a aba continua no mesmo lugar, com a rota nova.
    func replace(_ id: UUID, with route: BoardRoute) {
        guard let index = tabs.firstIndex(where: { $0.id == id }), Self.boardID(of: route) != nil else { return }
        let old = tabs[index]
        navigationHistory.replaceRoute(old.route, with: route)
        let tab = BoardTab(id: UUID(), session: newSession(for: route), placeholderTitle: old.title)
        tabs[index] = tab
        loadStarted.remove(old.id)
        if selectedID == old.id {
            selectedID = nil
            activate(tab)
        }
        libraryRevision &+= 1
        Task.immediate { @MainActor in await old.session.handleWindowWillClose() }  // marcada como "fechando" já, como em `close`
    }

    /// A aba que tinha a sessão (o `RootView` conhece a sessão, não a aba).
    func tabID(of session: BoardWindowSession) -> UUID? {
        tabs.first { $0.session === session }?.id
    }

    /// Abre (ou volta para) o mural, traz a janela para a frente e devolve o teclado a ele.
    func showBoard(_ route: BoardRoute, title: String?) {
        open(route, title: title)
        showWindow()
        focusBoard()
    }

    /// Devolve o teclado ao mural da aba ativa.
    func focusBoard() {
        boardFocusRequest &+= 1
    }

    /// Só mural salvo e que a pessoa pode editar: o rascunho de exemplo não tem nome próprio e o mural recebido só para leitura
    /// recusaria a gravação.
    func canRename(_ entry: BoardLibraryEntry) -> Bool {
        #if DEBUG
        !entry.route.isDraft && entry.manifest.cloud?.isViewOnly != true
        #else
        !entry.route.isDraft
        #endif
    }

    /// Abre a folha de nome para o mural; ignora o que não pode ser renomeado.
    func requestRename(_ entry: BoardLibraryEntry) {
        guard canRename(entry) else { return }
        renameRequest = BoardRenameRequest(id: entry.manifest.id, name: entry.manifest.name)
    }

    func canRename(_ tab: BoardTab) -> Bool {
        #if DEBUG
        if case .saved = tab.route { return tab.session.cloud?.isViewOnly != true }
        #else
        if case .saved = tab.route { return true }
        #endif
        return false
    }

    /// O mesmo para a aba (o mural aberto), que sabe o título e a permissão pela sessão.
    func requestRename(_ tab: BoardTab) {
        guard canRename(tab), case .saved(let id) = tab.route else { return }
        renameRequest = BoardRenameRequest(id: id, name: tab.title)
    }

    /// Grava o nome e manda a barra lateral reler a lista; `false` se não pegou.
    func rename(_ request: BoardRenameRequest, to name: String) async -> Bool {
        guard await renameBoard?(request.id, name) == true else { return false }
        libraryDidChange()
        return true
    }

    /// Mural renomeado, criado ou importado: a barra lateral relê a lista.
    func libraryDidChange() {
        libraryRevision &+= 1
        onLibraryChanged?()
    }

    // MARK: Janela

    /// Registra a janela que apareceu. Devolve `false` se já existe outra: a nova deve se fechar.
    func attach(_ newWindow: NSWindow) -> Bool {
        if let window, window !== newWindow, window.isVisible || window.isMiniaturized {
            return false
        }
        window = newWindow
        dockPresence(true)
        return true
    }

    /// A janela principal fechou; as abas são encerradas por `closeAll()`. Sem janela, o app sai do Dock.
    func detachWindow() {
        window = nil
        dockPresence(false)
    }

    /// Os menus dizem como abrir a janela: só eles têm a ação do SwiftUI mesmo quando não há janela.
    func registerWindowOpener(_ open: @escaping @MainActor () -> Void) {
        openMainWindow = open
    }

    /// Traz a janela para a frente ou, sem janela, abre uma.
    func showWindow() {
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        } else {
            openMainWindow?()
        }
    }

    /// Pede a janela e espera ela se prender ao modelo, até o prazo. Numa abertura a frio, a janela restaura as abas guardadas ao
    /// se prender, se o modelo ainda está vazio: abrir uma aba antes disso pularia a restauração e a próxima gravação
    /// apagaria o conjunto da pessoa. Vencido o prazo, devolve assim mesmo (abrir sem a restauração é melhor que falhar).
    func waitForWindow(timeout: Duration = .seconds(5)) async {
        showWindow()
        let deadline = ContinuousClock.now + timeout
        while window == nil, ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
    }

    /// Visualizar › Mostrar Todos os Murais: a janela com a barra lateral aberta.
    func showAllMurals() {
        isSidebarVisible = true
        showWindow()
    }

    func requestNewBoard() {
        request = .newBoard
        showWindow()
    }

    /// Liga ou desliga a galeria. Ligada, o mural da aba ativa sai da tela como numa troca de aba (a posição do canvas fica
    /// guardada); desligada, ele volta.
    func setGalleryShown(_ shown: Bool) {
        guard shown != showsGallery else { return }
        showsGallery = shown
        if let selected {
            if shown {
                selected.session.suspendPresentation()
            } else {
                selected.session.resumePresentation()
                focusBoard()
            }
        }
        recordCurrentNavigation()
    }

    /// O clique no cabeçalho de uma seção da barra lateral: mostra a galeria com aquele filtro; clicar de novo no mesmo volta a
    /// "Todos os murais".
    func toggleGalleryFilter(_ filter: GalleryFilter) {
        galleryFilter = galleryFilter == filter && (showsGallery || tabs.isEmpty) ? .all : filter
        setGalleryShown(true)
        recordCurrentNavigation()
    }

    /// Expandir em outra seção move o resumo para lá; na mesma, recolhe.
    func toggleSidebarRow(_ boardID: BoardID, section: String) {
        expandedSidebarRows[boardID] = expandedSidebarRows[boardID] == section ? nil : section
    }

    func isSidebarRowExpanded(_ boardID: BoardID, section: String) -> Bool {
        expandedSidebarRows[boardID] == section
    }

    func requestNewBoardFolder() {
        request = .newBoardFolder
        // A pasta nova aparece na barra lateral: ela se abre para a pessoa ver onde a pasta ficou.
        isSidebarVisible = true
        showWindow()
    }

    func requestTutorial() {
        request = .tutorial
        showWindow()
    }

    func requestOpenPackage() {
        request = .openPackage
        showWindow()
    }

    /// Abre os murais que o Finder mandou abrir (um ou vários de uma vez). A janela os importa quando existir e tiver restaurado
    /// as abas guardadas.
    func requestOpenPackages(_ urls: [URL], allowOpenExisting: Bool = true) {
        guard !urls.isEmpty else { return }
        pendingPackages.append(PackageBatch(urls: urls, allowOpenExisting: allowOpenExisting))
        if allowOpenExisting { showWindow() }
    }

    func beginPackageBatch() -> PackageBatch? {
        guard !isImportingPackages, packageNotice == nil, !pendingPackages.isEmpty, !isShowingSheet() else { return nil }
        isImportingPackages = true
        return pendingPackages.removeFirst()
    }

    func finishPackageBatch(_ notice: WindowAlert?) {
        packageNotice = notice
        isImportingPackages = false
    }

    #if DEBUG
    /// A aba ativa e o controlador, quando o mural dela pode ser compartilhado: um mural salvo (não o rascunho de exemplo) e a
    /// sincronização ligada. O botão Compartilhar da barra, a largura da faixa de abas e o item do menu seguem esta regra.
    var shareTarget: (tab: BoardTab, sync: CloudSyncController)? {
        guard let sync = cloudSync(), sync.isEnabled, let tab = selected, case .saved = tab.route else { return nil }
        return (tab, sync)
    }

    /// O botão Compartilhar da aba ativa está habilitado: o mural já carregou, e só então se sabe se está no iCloud e com quem.
    var canShareSelected: Bool {
        hasVisibleBoard && shareTarget?.tab.session.model != nil
    }

    /// Arquivo › Compartilhar…: abre o popover de compartilhamento do mural da aba ativa.
    func requestShareSelected() {
        guard canShareSelected, let selected else { return }
        request = .share(selected.route)
        showWindow()
    }
    #endif

    // MARK: Biblioteca

    /// Cria o mural com o nome dado (vazio vira "Mural sem título") e o abre numa aba.
    func createBoard(named value: String) async throws {
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.isEmpty ? BoardName.untitled : name
        let route = try await registry.library.createNamedBoard(title)
        open(route, title: title)
    }

    func refreshDraftAvailability() async {
        resumeDraftAvailable = (try? await registry.library.lifecycleState())?.lifecycle == .draft
    }

    /// Arquivo › Retomar Rascunho de Exemplo: abre o rascunho, se ele ainda for rascunho.
    func resumeDraft() async {
        guard let state = try? await registry.library.lifecycleState(), state.lifecycle == .draft else {
            resumeDraftAvailable = false
            return
        }
        resumeDraftAvailable = true
        open(.welcomeDraft(state.stableWelcomeID))
        showWindow()
    }

    // MARK: Restauração

    var snapshot: MuralTabsSnapshot {
        MuralTabsSnapshot(
            entries: tabs.map { .init(route: $0.route, title: $0.title) },
            selectedIndex: tabs.firstIndex { $0.id == selectedID })
    }

    /// Reabre as abas guardadas pela janela, sem repetir mural nem a rota da biblioteca. Só a aba ativa
    /// carrega agora; as outras carregam quando forem escolhidas.
    func restore(_ snapshot: MuralTabsSnapshot) {
        guard tabs.isEmpty else { return }
        let selectedRoute = snapshot.selectedIndex.flatMap {
            snapshot.entries.indices.contains($0) ? snapshot.entries[$0].route : nil
        }
        var seen: Set<BoardID> = []
        for entry in snapshot.entries {
            guard let boardID = Self.boardID(of: entry.route), seen.insert(boardID).inserted else { continue }
            tabs.append(BoardTab(id: UUID(), session: newSession(for: entry.route), placeholderTitle: entry.title))
        }
        guard let first = tabs.first else { return }
        navigationHistory.performReplay {
            activate(tabs.first { $0.route == selectedRoute } ?? first)
        }
        navigationHistory.syncCurrent(currentNavigationLocation)
        libraryRevision &+= 1
    }

    // MARK: Apagar mural

    /// O papel da pessoa num mural do iCloud, para escolher a exclusão e os rótulos dos menus: `nil` num mural só deste Mac ou com a
    /// sincronização desligada (a exclusão é então a local, mesmo que o manifesto ainda tenha `cloud`).
    func role(for cloud: BoardCloudInfo?) -> BoardCloudInfo.Database? {
        #if DEBUG
        guard cloudSync()?.isEnabled == true else { return nil }
        return cloud?.database
        #else
        return nil
        #endif
    }

    /// Pede a confirmação para excluir o mural (a janela pergunta). O que a confirmação faz depende do papel da pessoa nele, lido do
    /// manifesto agora (a lista da barra lateral pode estar desatualizada): excluir só daqui, excluir em todos os Macs do dono ou
    /// sair de um mural recebido.
    func requestDelete(_ route: BoardRoute, name: String) async {
        guard Self.boardID(of: route) != nil else { return }
        #if DEBUG
        let kind: BoardDeletionRequest.Kind
        switch await cloudRole(of: route) {
        case nil: kind = .local
        case (.shared, _, _)?: kind = .leave
        case (.private, let participants, let publicLink)?: kind = .everywhere(participants: participants, publicLink: publicLink)
        }
        deletionRequest = BoardDeletionRequest(route: route, name: name, kind: kind)
        #else
        deletionRequest = BoardDeletionRequest(route: route, name: name)
        #endif
        showWindow()
    }

    /// Arquivo › Apagar Mural… (ou Sair do Mural Compartilhado…): o mural da aba ativa.
    func requestDeleteSelected() async {
        guard let selected else { return }
        await requestDelete(selected.route, name: selected.title)
    }

    /// Pede a confirmação para tirar do iCloud o mural do dono: ele continua neste Mac e sai dos outros. Não faz nada para o mural
    /// que não é do dono no iCloud.
    func requestRemoveFromICloud(_ route: BoardRoute, name: String) async {
        #if DEBUG
        guard case (.private, let participants, let publicLink)? = await cloudRole(of: route) else { return }
        deletionRequest = BoardDeletionRequest(
            route: route, name: name, kind: .removeFromICloud(participants: participants, publicLink: publicLink))
        showWindow()
        #endif
    }

    /// Faz o que a janela confirmou, conforme o tipo do pedido.
    /// - Throws: o erro da exclusão, da saída ou da retirada do iCloud; `CloudSyncControllerError.disabled` se a sincronização foi
    ///   desligada depois do pedido.
    func perform(_ request: BoardDeletionRequest) async throws {
        guard let boardID = Self.boardID(of: request.route) else { throw BoardLibraryError.unavailableRoute(request.route) }
        #if DEBUG
        switch request.kind {
        case .local:
            try await deleteBoard(request.route)
            onBoardDeletedByUser?(boardID)
        case .everywhere:
            try await enabledCloudSync().deleteEverywhere(boardID)
            onBoardDeletedByUser?(boardID)
        case .leave:
            try await enabledCloudSync().leaveShared(boardID)
        case .removeFromICloud:
            try await enabledCloudSync().removeFromICloud(boardID)
        }
        #else
        try await deleteBoard(request.route)
        onBoardDeletedByUser?(boardID)
        #endif
    }

    #if DEBUG
    private func enabledCloudSync() throws -> CloudSyncController {
        guard let sync = cloudSync(), sync.isEnabled else { throw CloudSyncControllerError.disabled }
        return sync
    }

    /// O banco do `cloud` do manifesto do mural, lido agora, e quantos convidados já aceitaram o convite (de `shareStates`). `nil`
    /// para o rascunho, o mural só deste Mac ou sem sincronização ligada.
    private func cloudRole(of route: BoardRoute) async -> (database: BoardCloudInfo.Database, participants: Int, publicLink: Bool)? {
        guard case .saved(let id) = route, let sync = cloudSync(),
            let database = role(for: (try? await registry.library.open(route))?.manifest.cloud)
        else { return nil }
        let share = sync.shareStates[id]
        return (database, share?.participants.count { $0.isAccepted } ?? 0, share.map { $0.publicPermission != .none } ?? false)
    }
    #endif

    /// Exclui o mural: fecha a aba dele gravando o que faltava, aposenta a sessão (nenhuma gravação tardia
    /// recria o pacote) e manda o pacote para o Lixo. A janela continua aberta, mesmo sem abas.
    func deleteBoard(_ route: BoardRoute) async throws {
        guard let boardID = Self.boardID(of: route) else { throw BoardLibraryError.unavailableRoute(route) }
        // Fechar a aba não para a música, mas o mural apagado não tem mais de onde ela vir.
        musicPlayback.stop(boardID: boardID)
        expandedSidebarRows[boardID] = nil
        if let tab = tab(for: boardID), let closing = removeTab(tab.id) {
            await closing.session.handleWindowWillClose()
        }
        // Espera também sessões recém-fechadas ou avulsas (`BoardDelivery`) que ainda estejam gravando este mural.
        for session in OpenBoardSessions.shared.live where session.boardID == boardID {
            await session.handleWindowWillClose()
        }
        await registry.close(boardID)
        try await registry.library.deleteBoard(route)
        removeBoardCaches(boardID)
        navigationHistory.removeBoard(boardID)
        navigationHistory.syncCurrent(currentNavigationLocation)
        libraryRevision &+= 1
        await refreshDraftAvailability()
    }

    // MARK: Interno

    /// Tira a aba da lista e escolhe a vizinha da direita (ou da esquerda). Não grava nem fecha a janela.
    private func removeTab(_ id: UUID) -> BoardTab? {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = tabs.remove(at: index)
        loadStarted.remove(removed.id)
        if id == selectedID {
            selectedID = nil
            if let next = tabs.indices.contains(index) ? tabs[index] : tabs.last {
                activate(next)
            }
        }
        if tabs.isEmpty {
            isSidebarVisible = true
            recordCurrentNavigation()
        }
        libraryRevision &+= 1
        return removed
    }

    /// Pausa a aba que sai e mostra a que entra (carregando-a na primeira vez).
    private func activate(_ tab: BoardTab) {
        tab.session.beginTabSwitchSignpost()
        if let current = selected, current.id != tab.id {
            current.session.suspendPresentation()
        }
        // A sessão da aba que estava na frente da galeria já foi suspensa ao ligá-la; a desta aba é retomada logo abaixo.
        showsGallery = false
        selectedID = tab.id
        if loadStarted.insert(tab.id).inserted {
            let session = tab.session
            Task { await session.load() }
        } else {
            tab.session.resumePresentation()
        }
        recordCurrentNavigation()
    }

    private func selectNeighbor(offset: Int) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == selectedID }) else { return }
        let next = (index + offset + tabs.count) % tabs.count
        select(tabs[next].id)
    }

    private static func boardID(of route: BoardRoute) -> BoardID? {
        switch route {
        case .library: nil
        case .welcomeDraft(let id), .saved(let id): id
        }
    }
}
