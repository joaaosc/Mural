import AppKit
import MuralKit
import SwiftUI

/// A janela do Mural, como a do Safari no layout compacto: abas na mesma linha dos botões da janela,
/// o botão da barra lateral (todos os murais) ao lado dos semáforos e "+" para um mural novo.
///
/// O app tem uma janela só. Uma segunda que apareça (por exemplo, restaurada de uma versão em que cada
/// mural tinha a sua) não mostra nada, entrega a vez à primeira e se fecha.
struct MuralWindowView: View {
    /// Identificador da cena da janela (`openWindow(id:)`).
    static let sceneID = "main"

    let tabs: MuralTabs

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// O desfazer da janela: os botões da barra o acompanham.
    @Environment(\.undoManager) private var undoManager
    @State private var undoState = UndoState()

    /// Abas abertas e aba ativa, para reabrir junto com a janela (segue a preferência do sistema).
    @SceneStorage("mural.tabs") private var storedTabs = ""
    @SceneStorage("mural.sidebar") private var storedSidebar = false
    @State private var role = WindowRole.pending
    @State private var windowWidth: CGFloat = 1240
    @State private var isNewBoardPresented = false
    @State private var boardNameDraft = ""
    @State private var isNewFolderPresented = false
    @State private var folderNameDraft = ""
    @State private var isPackageImporterPresented = false
    /// O popover do botão Compartilhar está aberto (pelo botão ou por Arquivo › Compartilhar…).
    @State private var isSharePresented = false
    @State private var isTutorialPresented = false
    @AppStorage(TutorialPreference.showsButtonKey) private var showsTutorialButton = true
    @AppStorage(BoardGalleryLayout.storageKey) private var galleryLayout = BoardGalleryLayout.grid
    @State private var alert: WindowAlert?
    /// Quais murais importados de arquivo ainda não podem buscar na internet; `nil` fora do app.
    @Environment(RemoteContentConsent.self) private var remoteContent: RemoteContentConsent?

    /// Largura mínima do mural ao lado da barra lateral; abaixo disso a barra se recolhe sozinha.
    private static let minimumBoardWidth: CGFloat = 520

    /// Cabe a barra lateral (e a linha divisória) sem deixar o mural menor que o mínimo.
    private var sidebarFits: Bool { windowWidth >= MuralsSidebar.width + 1 + Self.minimumBoardWidth }

    /// A barra aparece quando a pessoa a quer e cabe. Sem nenhuma aba ela fica à mostra mesmo em janela estreita: é o único
    /// caminho para abrir um mural. `isSidebarVisible` e `storedSidebar` não mudam ao recolher, então a preferência volta
    /// sozinha quando a janela crescer.
    private var showsSidebar: Bool { tabs.isSidebarVisible && (tabs.tabs.isEmpty || sidebarFits) }

    private enum WindowRole {
        case pending, primary, extra
    }

    /// Largura que a faixa de abas pede à barra (ver `ToolbarLayout`).
    private var stripWidth: CGFloat {
        ToolbarLayout.stripWidth(
            windowWidth: windowWidth, sidebarWidth: showsSidebar ? MuralsSidebar.width : nil,
            hasICloudShare: tabs.shareTarget != nil)
    }

    var body: some View {
        Group {
            if role == .primary {
                window
            } else {
                Color.clear
            }
        }
        .frame(minWidth: Self.minimumBoardWidth, minHeight: 500)
        .background {
            WindowLifecycleObserver(onAttach: attach) {
                guard role == .primary else { return }
                // Sem janela, nenhum mural está na frente: volta o tema padrão do app.
                ThemeStore.shared.activate(boardTheme: nil)
                tabs.detachWindow()
                Task { await tabs.closeAll() }
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    /// Barra lateral e mural lado a lado numa view só, e não num `NavigationSplitView`: dentro da coluna de
    /// conteúdo dele, o mural não recebe o teclado ao aparecer, e o ⌘V logo depois de abrir não chegaria.
    private var window: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                MuralsSidebar(tabs: tabs)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
                Divider()
                    .ignoresSafeArea()
            }
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // Antes da animação, para ela interpolar o `progress` do marco (ver `SidebarTransition`).
        .modifier(SidebarTransition(isShown: showsSidebar))
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: showsSidebar)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            windowWidth = $0
        }
        // O mural da frente pode ter tema próprio; sem aba, vale o padrão do app.
        .onChange(of: tabs.selectedThemeName, initial: true) { _, name in ThemeStore.shared.activate(boardTheme: name) }
        .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) { _, _ in undoState.attach(undoManager) }
        // Os comandos de menu e o miniplayer precisam saber se a barra lateral cabe.
        .onChange(of: sidebarFits, initial: true) { _, fits in tabs.windowFitsSidebar = fits }
        .toolbar(removing: .title)
        .toolbar(id: "mural") { toolbarItems }
        // Diz aos comandos de menu que existe a janela principal com a barra (habilita "Personalizar Barra de Ferramentas…").
        .focusedSceneValue(\.customizableToolbarAvailable, role == .primary)
        .environment(tabs)
        .sheet(isPresented: $isNewBoardPresented) {
            NameSheet(
                title: "Novo mural", text: $boardNameDraft, actionTitle: "Criar", validate: BoardName.issue(in:),
                onCancel: { isNewBoardPresented = false }, onConfirm: createBoard)
        }
        .sheet(isPresented: $isNewFolderPresented) {
            // Sem regra de nome: a pasta não vira arquivo, e sem texto ela se chama "Pasta sem nome".
            NameSheet(
                title: "Nova pasta de murais", placeholder: "Nome da pasta", text: $folderNameDraft, actionTitle: "Criar",
                onCancel: { isNewFolderPresented = false }, onConfirm: createBoardFolder)
        }
        .sheet(isPresented: $isTutorialPresented) {
            TutorialView { isTutorialPresented = false }
        }
        .fileImporter(
            isPresented: $isPackageImporterPresented,
            allowedContentTypes: [.muralPackage],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let source = urls.first { importPackage(from: source) }
            case .failure(let error):
                if !error.isFileImporterCancellation {
                    alert = WindowAlert(title: "Não foi possível importar o mural", message: error.localizedDescription)
                }
            }
        }
        .alert(
            alert?.title ?? "",
            isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } }),
            presenting: alert
        ) { alert in
            // Aviso do iCloud: o OK o dispensa. Os outros alertas ficam com o botão padrão. O aviso de falta de acesso ao Live Share
            // traz o convite e oferece pedir acesso ao dono do mural.
            if let noticeID = alert.noticeID {
                if let url = alert.requestAccessURL {
                    Button("Pedir Acesso") {
                        CloudSyncController.current?.dismissNotice(noticeID)
                        Task { await CloudSyncController.current?.requestAccess(to: url) }
                    }
                    Button("Agora Não", role: .cancel) { CloudSyncController.current?.dismissNotice(noticeID) }
                } else {
                    Button("OK") { CloudSyncController.current?.dismissNotice(noticeID) }
                }
            }
        } message: { alert in
            Text(alert.message)
        }
        .confirmationDialog(
            tabs.deletionRequest?.title ?? "",
            isPresented: Binding(
                get: { tabs.deletionRequest != nil }, set: { if !$0 { tabs.deletionRequest = nil } }),
            titleVisibility: .visible,
            presenting: tabs.deletionRequest
        ) { request in
            Button(request.confirmTitle, role: request.isDestructive ? .destructive : nil) { delete(request) }
            Button("Cancelar", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
        .onChange(of: tabs.request) { _, _ in consumeRequest() }
        // O popover é do mural da aba: trocar de aba, ou o botão perder o sentido (mural excluído, ainda carregando), o fecha.
        .onChange(of: tabs.selectedID) { _, _ in isSharePresented = false }
        .onChange(of: tabs.canShareSelected) { _, canShare in if !canShare { isSharePresented = false } }
        // Os avisos de murais que saíram do iCloud usam o alerta da janela, um de cada vez.
        .onChange(of: CloudSyncController.current?.notices, initial: true) { _, _ in presentNextNotice() }
        .onChange(of: alert?.id) { _, id in if id == nil { presentNextNotice() } }
        .onChange(of: tabs.snapshot) { _, snapshot in storedTabs = snapshot.storage }
        .onChange(of: tabs.isSidebarVisible) { _, visible in storedSidebar = visible }
        .onOpenURL { source in
            guard source.pathExtension.lowercased() == "mural" else { return }
            importPackage(from: source)
        }
    }

    // MARK: Barra de ferramentas

    /// A barra da janela, personalizável pelo sistema (Visualizar › Personalizar Barra de Ferramentas…). Os itens são os
    /// padrão do sistema, sem vidro desenhado à mão: itens vizinhos no mesmo lugar formam um grupo só, e o espaço fixo
    /// separa um grupo do outro. O que não couber vai para o menu de transbordo, que o próprio sistema mantém.
    ///
    /// Os identificadores dos itens ("sidebar", "zoom", "undo", "redo", "theme", "favorite", "tabs", "panel", "export",
    /// "info", "help", "icloud-share", "gallery-grid", "gallery-list", "new-board-folder", "new-board") são contrato
    /// estável: o sistema grava a personalização da pessoa por eles, então renomear ou remover um id desfaz a escolha
    /// dela. Item novo entra com id novo. Os `ToolbarSpacer` são personalizáveis: "Restaurar o conjunto padrão" na paleta
    /// devolve a separação original entre os grupos.
    @ToolbarContentBuilder
    private var toolbarItems: some CustomizableToolbarContent {
        leadingItems
        tabsItem
        trailingItems
        creationItems
    }

    // O construtor de itens aceita no máximo dez por bloco: por isso a barra é montada em quatro partes.
    @ToolbarContentBuilder
    private var leadingItems: some CustomizableToolbarContent {
        // Esquerda: barra lateral | zoom | histórico | documento (tema, favorito).
        //
        // Por que `.secondaryAction` e não `.navigation` para o que vem depois da barra lateral: o sistema trata todos os
        // itens `.navigation` como um grupo de navegação só e ignora o `ToolbarSpacer` entre eles (tudo virava uma cápsula
        // única). Em `.automatic` o espaço separa os grupos, mas os itens caem à direita da faixa; em `.secondaryAction` eles
        // ficam à esquerda da faixa e cada grupo mantém a própria cápsula.
        ToolbarItem(id: "sidebar", placement: .navigation) {
            Button("Murais", systemImage: "sidebar.left") { tabs.isSidebarVisible.toggle() }
                .disabled(!tabs.canToggleSidebar)
                .help(
                    !tabs.canToggleSidebar
                        ? "A janela está estreita demais para mostrar os murais ao lado do mural"
                        : tabs.isSidebarVisible ? "Ocultar os murais (⌃⌘S)" : "Mostrar todos os murais (⌃⌘S)"
                )
                .accessibilityIdentifier("murals-sidebar-button")
        }
        .customizationBehavior(.disabled)
        ToolbarSpacer(.fixed, placement: .secondaryAction)
        ToolbarItem(id: "zoom", placement: .secondaryAction) {
            ZoomToolbarMenu(tabs: tabs)
        }
        .visibilityPriority(.low)
        ToolbarSpacer(.fixed, placement: .secondaryAction)
        // Histórico: desfazer e refazer lado a lado formam um grupo só.
        ToolbarItem(id: "undo", placement: .secondaryAction) {
            UndoToolbarButton(state: undoState)
        }
        .visibilityPriority(.low)
        ToolbarItem(id: "redo", placement: .secondaryAction) {
            RedoToolbarButton(state: undoState)
        }
        .visibilityPriority(.low)
        ToolbarSpacer(.fixed, placement: .secondaryAction)
        ToolbarItem(id: "theme", placement: .secondaryAction) {
            ThemeToolbarButton(tabs: tabs)
        }
        .visibilityPriority(.low)
        ToolbarItem(id: "favorite", placement: .secondaryAction) {
            FavoriteToolbarButton(tabs: tabs)
        }
        .visibilityPriority(.low)
        // Sem este espaço o sistema funde o grupo do documento com a faixa de abas numa cápsula só.
        ToolbarSpacer(.fixed, placement: .secondaryAction)
    }

    @ToolbarContentBuilder
    private var tabsItem: some CustomizableToolbarContent {
        // Centro: a faixa de abas. O vidro é o do sistema, igual ao dos outros itens; a largura vem de `ToolbarLayout`.
        ToolbarItem(id: "tabs", placement: .principal) {
            BoardTabStrip(tabs: tabs, width: stripWidth)
        }
        .customizationBehavior(.disabled)
        .visibilityPriority(.high)
    }

    @ToolbarContentBuilder
    private var trailingItems: some CustomizableToolbarContent {
        // Direita: ações do mural | iCloud | galeria | criar (em `creationItems`).
        ToolbarItem(id: "panel", placement: .primaryAction) {
            Button("Painel de murais", systemImage: "rectangle.on.rectangle") {
                MenuBarController.shared.presentCentered()
            }
            .help("Abrir o painel de murais")
            .accessibilityIdentifier("toolbar-panel")
        }
        .visibilityPriority(.low)
        ToolbarItem(id: "export", placement: .primaryAction) {
            ShareExportToolbarMenu(tabs: tabs)
        }
        .visibilityPriority(.low)
        ToolbarItem(id: "info", placement: .primaryAction) {
            BoardInfoToolbarButton(tabs: tabs)
        }
        .visibilityPriority(.low)
        // Itens opcionais ficam sempre declarados e se escondem com `hidden`: a lista de itens do `toolbar(id:)` não muda, então
        // a personalização gravada (ordem e itens) não se perde quando a condição liga e desliga. Quem desligou o botão nos
        // Ajustes não o vê na barra.
        ToolbarItem(id: "help", placement: .primaryAction) {
            TutorialToolbarButton(isPresented: $isTutorialPresented)
        }
        .visibilityPriority(.low)
        .hidden(!showsTutorialButton)
        ToolbarSpacer(.fixed, placement: .primaryAction)
        // Só aparece com mural salvo e sincronização ligada.
        ToolbarItem(id: "icloud-share", placement: .primaryAction) {
            if let target = tabs.shareTarget {
                ShareToolbarControl(tab: target.tab, tabs: tabs, sync: target.sync, isPresented: $isSharePresented)
            }
        }
        .visibilityPriority(.high)
        .hidden(tabs.shareTarget == nil)
        ToolbarSpacer(.fixed, placement: .primaryAction)
            .hidden(tabs.shareTarget == nil)
    }

    @ToolbarContentBuilder
    private var creationItems: some CustomizableToolbarContent {
        // Galeria: grade e lista lado a lado; cada botão liga a galeria naquele formato, e o que está ligado a desliga.
        ToolbarItem(id: "gallery-grid", placement: .primaryAction) {
            Toggle("Galeria em grade", systemImage: "square.grid.2x2", isOn: galleryBinding(.grid))
                .toggleStyle(.button)
                .help("Mostrar os murais em grade")
                .accessibilityIdentifier("gallery-grid")
        }
        .visibilityPriority(.low)
        ToolbarItem(id: "gallery-list", placement: .primaryAction) {
            Toggle("Galeria em lista", systemImage: "list.bullet", isOn: galleryBinding(.list))
                .toggleStyle(.button)
                .help("Mostrar os murais em lista")
                .accessibilityIdentifier("gallery-list")
        }
        .visibilityPriority(.low)
        ToolbarSpacer(.fixed, placement: .primaryAction)
        // Criar: pasta de murais e mural novo lado a lado, no mesmo grupo.
        ToolbarItem(id: "new-board-folder", placement: .primaryAction) {
            Button("Nova pasta de murais", systemImage: "folder.badge.plus", action: tabs.requestNewBoardFolder)
                .disabled(!canEditOrganization)
                .help("Nova pasta de murais na barra lateral")
                .accessibilityIdentifier("sidebar-new-folder")
        }
        .visibilityPriority(.low)
        ToolbarItem(id: "new-board", placement: .primaryAction) {
            Button("Novo mural", systemImage: "plus", action: tabs.requestNewBoard)
                .help("Novo mural (⌘N)")
                .accessibilityIdentifier("new-board-button")
        }
        .customizationBehavior(.disabled)
        .visibilityPriority(.high)
    }

    /// A galeria aparece: sem abas, sempre; com abas, quando a pessoa a liga.
    private var showsGallery: Bool { tabs.tabs.isEmpty || tabs.showsGallery }

    /// Ligado quando a galeria está à mostra naquele formato. Ligar troca o formato e mostra a galeria; desligar volta ao mural
    /// da aba (sem abas não há para onde voltar, e a galeria fica).
    private func galleryBinding(_ layout: BoardGalleryLayout) -> Binding<Bool> {
        Binding(
            get: { showsGallery && galleryLayout == layout },
            set: { isOn in
                if isOn {
                    galleryLayout = layout
                    tabs.setGalleryShown(true)
                } else {
                    tabs.setGalleryShown(false)
                }
            })
    }

    /// O índice de favoritos e pastas já foi lido e pode ser gravado.
    private var canEditOrganization: Bool {
        tabs.organization.map { $0.isLoaded && !$0.isReadOnly } ?? false
    }

    private var detail: some View {
        Group {
            // A galeria entra no lugar do conteúdo da aba, que sai da tela como numa troca de aba.
            if showsGallery {
                BoardGalleryView(tabs: tabs)
            } else if let tab = tabs.selected {
                BoardTabContent(tab: tab, tabs: tabs)
                    .id(tab.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Fora do `.id(tab.id)`: o miniplayer sobrevive à troca de aba.
        .overlayPreferenceValue(NowPlayingObstacleKey.self) { anchors in
            GeometryReader { proxy in
                NowPlayingOverlay(tabs: tabs, obstacles: anchors.map { proxy[$0] }, container: proxy.size)
            }
        }
    }

    // MARK: Janela única

    private func attach(_ window: NSWindow) {
        // Fora da atualização da view: o AppKit avisa no meio da montagem da janela.
        Task { @MainActor in
            guard role == .pending else { return }
            guard tabs.attach(window) else {
                role = .extra
                tabs.showWindow()
                window.close()
                return
            }
            role = .primary
            // A largura real da janela, em vez do palpite de 1240 pt, vale já para a primeira conta da faixa.
            if let width = window.contentView?.bounds.width, width > 0 { windowWidth = width }
            configureToolbar(of: window)
            if tabs.tabs.isEmpty {
                if let snapshot = MuralTabsSnapshot(storage: storedTabs), !snapshot.entries.isEmpty {
                    tabs.restore(snapshot)
                    tabs.isSidebarVisible = storedSidebar
                } else {
                    tabs.isSidebarVisible = true
                }
            }
            consumeRequest()
        }
    }

    /// A barra mostra só ícones, e a pessoa não troca isso: a conta da faixa de abas (`ToolbarLayout`) foi medida assim, e
    /// com rótulos de texto os itens ocupariam mais largura.
    private func configureToolbar(of window: NSWindow) {
        guard let toolbar = window.toolbar else { return }
        toolbar.displayMode = .iconOnly
        toolbar.allowsDisplayModeCustomization = false
    }

    // MARK: Novo mural e importação

    private func consumeRequest() {
        guard role == .primary, let request = tabs.request else { return }
        tabs.request = nil
        switch request {
        case .newBoard:
            boardNameDraft = ""
            isNewBoardPresented = true
        case .newBoardFolder:
            folderNameDraft = ""
            isNewFolderPresented = true
        case .openPackage:
            isPackageImporterPresented = true
        case .tutorial:
            isTutorialPresented = true
        case .share(let route):
            // O pedido vale para a aba que estava ativa ao pedir; quem trocou de aba nesse meio-tempo não vê o popover de outro mural.
            isSharePresented = tabs.selected?.route == route && tabs.canShareSelected
        }
    }

    /// Mostra o aviso mais antigo do iCloud quando a janela não tem outro alerta na frente.
    private func presentNextNotice() {
        guard alert == nil, let notice = CloudSyncController.current?.notices.first else { return }
        alert = WindowAlert(
            title: notice.title, message: notice.message, noticeID: notice.id, requestAccessURL: notice.requestAccessURL)
    }

    private func createBoard() {
        isNewBoardPresented = false
        let name = boardNameDraft
        Task {
            do {
                try await tabs.createBoard(named: name)
            } catch {
                alert = WindowAlert(
                    title: "Não foi possível criar o mural", message: error.localizedDescription)
            }
        }
    }

    /// Cria a pasta com a próxima cor da paleta e a deixa aberta, para os murais arrastados aparecerem nela.
    private func createBoardFolder() {
        isNewFolderPresented = false
        let name = folderNameDraft
        guard let organization = tabs.organization else { return }
        Task {
            let color = LibraryOrganizationModel.nextFolderColor(after: organization.organization.folders)
            let folder = await organization.createFolder(named: name, color: color)
            await organization.setSection(SidebarSections.folderID(folder.id), collapsed: false)
        }
    }

    /// Faz o que o diálogo confirmou (excluir, sair do mural recebido ou tirar do iCloud); o erro vira o alerta da janela.
    private func delete(_ request: BoardDeletionRequest) {
        tabs.deletionRequest = nil
        Task {
            do {
                try await tabs.perform(request)
            } catch {
                alert = WindowAlert(title: request.failureTitle, message: error.localizedDescription)
            }
        }
    }

    private func importPackage(from source: URL) {
        Task {
            if await openExistingBoard(forPackageAt: source) { return }
            do {
                let library = tabs.registry.library
                let result = try await MuralPackageImport.importAsCopy(from: source, using: library)
                // Antes de abrir o mural e a aba: o mural de um arquivo não busca nada na internet até a pessoa permitir.
                remoteContent?.block(result.boardID)
                let name = try await library.open(result.route)?.manifest.name ?? "Mural"
                tabs.open(result.route, title: name)
                tabs.libraryDidChange()
                alert = WindowAlert(
                    title: "Importação concluída",
                    message: "Mural ‘\(name)’ importado como uma cópia interna. O arquivo original não será alterado."
                        + Self.workspaceNotice(for: result.workspaceStatus))
            } catch {
                alert = WindowAlert(title: "Não foi possível importar o mural", message: error.localizedDescription)
            }
        }
    }

    /// Um `.mural` de um mural que este Mac já tem salvo (a cópia da pasta Mural do iCloud Drive, por exemplo) abre a aba do mural que
    /// já existe, sem importar uma segunda cópia nem alerta. O id vem do manifesto do pacote.
    /// - Returns: `true` se abriu o mural que já existe.
    private func openExistingBoard(forPackageAt source: URL) async -> Bool {
        let manifest = await SecurityScopedAccess.withAccess(to: [source]) {
            await DriveMirror.manifest(ofPackageAt: source)
        }
        guard let id = manifest?.id, let existing = try? await tabs.registry.library.open(.saved(id)) else { return false }
        tabs.open(.saved(id), title: existing.manifest.name)
        tabs.showWindow()
        return true
    }

    private static func workspaceNotice(for status: BoardPortableWorkspaceStatus) -> String {
        switch status {
        case .loaded:
            return ""
        case .missing:
            return " O estado visual estava ausente; a visualização padrão foi usada."
        case .corrupted(let filename):
            return " O estado visual estava corrompido (\(filename)); a visualização padrão foi usada."
        case .futureSchema(let version):
            return " O estado visual usa uma versão futura (\(version)); a visualização padrão foi usada."
        }
    }
}

/// Aviso simples da janela (criar ou importar um mural, ou um aviso do iCloud).
private struct WindowAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    /// O aviso do iCloud que este alerta mostra; `nil` nos demais.
    var noticeID: UUID?
    /// O convite cujo acesso a pessoa pode pedir ao dono (o aviso de falta de acesso ao Live Share); `nil` nos demais.
    var requestAccessURL: URL?
}

/// O conteúdo de uma aba: o mural, ou o carregamento, ou o erro com as saídas possíveis.
private struct BoardTabContent: View {
    let tab: BoardTab
    let tabs: MuralTabs

    var body: some View {
        let session = tab.session
        Group {
            if session.model != nil {
                RootView(session: session)
            } else if let error = session.error {
                ContentUnavailableView {
                    Label("Mural indisponível", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                } actions: {
                    Button("Tentar novamente") { Task { await session.retryLoad() } }
                    Button("Fechar aba") { tabs.close(tab.id) }
                }
            } else {
                ProgressView("Abrindo mural…")
            }
        }
        .navigationTitle(tab.title)
    }
}
