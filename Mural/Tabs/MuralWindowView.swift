import AppKit
import MuralKit
import SwiftUI

/// A janela do Buvard, como a do Safari no layout compacto: abas na mesma linha dos botões da janela,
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
    /// Cabe a barra lateral sem deixar o mural menor que o mínimo. Guarda só o resultado: a largura em si mudava a cada quadro
    /// do redimensionamento e refazia a raiz da janela inteira (lista e mural). Começa verdadeiro (a largura inicial é 1240).
    @State private var sidebarFits = true
    /// A barra da janela (AppKit): fica viva enquanto a janela existir, porque é a delegate do `NSToolbar`.
    @State private var windowToolbar: WindowToolbar?
    /// Leva o progresso da animação da lista à barra da janela (ver `SidebarEdgeLink`).
    @State private var sidebarEdge = SidebarEdgeLink()
    @State private var isNewBoardPresented = false
    @State private var boardNameDraft = ""
    @State private var isNewFolderPresented = false
    @State private var isPackageImporterPresented = false
    /// Folha de ajuda ou boas-vindas ativa (unificadas num único `.sheet(item:)` para nunca empilhar nem travar estado).
    @State private var helpSheet: HelpSheet?
    /// Próxima folha de ajuda/boas-vindas aguardando o fechamento da folha atual.
    @State private var pendingHelpSheet: HelpSheet?
    @State private var alert: WindowAlert?
    /// Quais murais importados de arquivo ainda não podem buscar na internet; `nil` fora do app.
    @Environment(RemoteContentConsent.self) private var remoteContent: RemoteContentConsent?

    /// Largura mínima do mural ao lado da barra lateral; abaixo disso a barra se recolhe sozinha.
    private static let minimumBoardWidth: CGFloat = 520

    static func fitsSidebar(width: CGFloat) -> Bool { width >= MuralsSidebar.width + minimumBoardWidth }

    /// A barra aparece quando a pessoa a quer e cabe. Sem nenhuma aba ela fica à mostra mesmo em janela estreita: é o único
    /// caminho para abrir um mural. `isSidebarVisible` e `storedSidebar` não mudam ao recolher, então a preferência volta
    /// sozinha quando a janela crescer.
    private var showsSidebar: Bool { tabs.isSidebarVisible && (tabs.tabs.isEmpty || sidebarFits) }

    private enum WindowRole {
        case pending, primary, extra
    }

    enum HelpSheet: String, Identifiable, Equatable {
        case tutorial, welcome
        var id: String { rawValue }
    }

    /// Coordena a transição entre folhas de ajuda/boas-vindas e outros modais da janela, evitando duas `.sheet` simultâneas.
    struct HelpSheetTransition: Equatable {
        var active: HelpSheet?
        var pending: HelpSheet?

        static func request(
            _ target: HelpSheet, active: HelpSheet?, hasOtherModal: Bool
        ) -> HelpSheetTransition {
            if active == target {
                return HelpSheetTransition(active: active, pending: nil)
            }
            if active != nil {
                return HelpSheetTransition(active: nil, pending: target)
            }
            if hasOtherModal {
                return HelpSheetTransition(active: nil, pending: target)
            }
            return HelpSheetTransition(active: target, pending: nil)
        }
    }

    private var hasOtherModalPresented: Bool {
        isNewBoardPresented || isNewFolderPresented || isPackageImporterPresented
            || tabs.renameRequest != nil || tabs.deletionRequest != nil || alert != nil
            || tabs.isImportingPackages || tabs.nextPackageActionID != nil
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
                Task.immediate { @MainActor in await tabs.closeAll() }
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
    }

    /// Barra lateral por cima do mural numa view só, e não num `NavigationSplitView`: dentro da coluna de
    /// conteúdo dele, o mural não recebe o teclado ao aparecer, e o ⌘V logo depois de abrir não chegaria.
    ///
    /// Como no macOS 27, o conteúdo ocupa a janela inteira e passa por baixo da lista de vidro, que vai de cima a baixo da janela.
    /// Com a lista à mostra, a largura dela vira área segura da esquerda do conteúdo (animada junto com ela): o mural, a galeria e as
    /// páginas começam à direita da lista, e só o que rola (o `ScrollView` do mural) e os fundos passam por baixo dela.
    private var window: some View {
        @Bindable var tabs = tabs
        return ZStack(alignment: .leading) {
            // Declarada antes do conteúdo, como era ao lado dele: a ordem do teclado e do VoiceOver começa pela lista. O `zIndex` a
            // põe por cima, também durante a transição de saída.
            if showsSidebar {
                MuralsSidebar(tabs: tabs)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
                    .zIndex(1)
            }
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaPadding(.leading, showsSidebar ? SidebarEdgeMetrics.sidebarExtent : 0)
        }
        // Embaixo da barra da janela (uma faixa só, por cima da lista de murais e do mural) fica a cor do mural inteira. Quem lê a
        // cor é a folha: lida aqui, cada passo do tema refazia a raiz da janela, com a lista de murais e o conteúdo.
        .background { ThemeFill(\.canvas, in: Rectangle()).ignoresSafeArea() }
        // Antes da animação, para ela interpolar o `progress` do marco (ver `SidebarTransition`).
        .modifier(SidebarTransition(isShown: showsSidebar, edge: sidebarEdge))
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: showsSidebar)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            let fits = Self.fitsSidebar(width: $0)
            if fits != sidebarFits { sidebarFits = fits }
        }
        // O mural da frente pode ter tema próprio; sem aba, vale o padrão do app.
        .onChange(of: tabs.selectedThemeName, initial: true) { _, name in ThemeStore.shared.activate(boardTheme: name) }
        .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) { _, _ in undoState.attach(undoManager) }
        // Os comandos de menu e o miniplayer precisam saber se a barra lateral cabe.
        .onChange(of: sidebarFits, initial: true) { _, fits in tabs.windowFitsSidebar = fits }
        // Diz aos comandos de menu que existe a janela principal com a barra (habilita "Personalizar Barra de Ferramentas…").
        .focusedSceneValue(\.customizableToolbarAvailable, role == .primary)
        .environment(tabs)
        // O nível de efeitos dos Ajustes, lido uma vez aqui e repassado a tudo o que está na janela (cartões, camadas).
        .visualEffectsLevelFromPreferences()
        .overlay { QuickOpenPanel(model: tabs.quickOpen) }
        .sheet(isPresented: $isNewBoardPresented) {
            NameSheet(
                title: String(localized: "Novo mural", comment: "Título da folha para criar um mural"), text: $boardNameDraft,
                actionTitle: "Criar", validate: BoardName.issue(in:),
                onCancel: { isNewBoardPresented = false }, onConfirm: createBoard)
        }
        .sheet(isPresented: $isNewFolderPresented) {
            // Sem regra de nome: a pasta não vira arquivo, e sem texto ela se chama "Pasta sem nome".
            FolderEditorSheet(
                title: "Nova Pasta de Murais", actionTitle: "Criar",
                onCancel: { isNewFolderPresented = false },
                onConfirm: createBoardFolder)
        }
        .sheet(item: Binding(get: { tabs.renameRequest }, set: { tabs.renameRequest = $0 })) { request in
            BoardRenameSheet(
                request: request, onCancel: { tabs.renameRequest = nil },
                onConfirm: { name in
                    tabs.renameRequest = nil
                    Task {
                        if await tabs.rename(request, to: name) { return }
                        alert = WindowAlert(
                            title: String(localized: "Não foi possível renomear o mural", comment: "Título de erro ao renomear um mural"),
                            message: String(
                                localized: "O nome não pôde ser gravado. Confira o mural e tente de novo.",
                                comment: "Erro ao gravar o nome de um mural"))
                    }
                })
        }
        .sheet(item: $helpSheet, onDismiss: presentPendingHelpSheet) { sheet in
            switch sheet {
            case .tutorial:
                TutorialView { helpSheet = nil }
            case .welcome:
                WelcomeSheet { helpSheet = nil }
            }
        }
        // Ajuda › Boas-vindas ao Buvard; `initial` pega o pedido feito antes de a janela existir.
        .onChange(of: WelcomeRequests.shared.isPending, initial: true) { _, isPending in
            if isPending, WelcomeRequests.shared.take() { requestHelpSheet(.welcome) }
        }
        .task { await presentWelcomeOnFirstLaunch() }
        .fileImporter(
            isPresented: $isPackageImporterPresented,
            allowedContentTypes: [.muralPackage, .legacyMuralPackage],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                tabs.requestOpenPackages(urls, allowOpenExisting: false)
            case .failure(let error):
                if !error.isFileImporterCancellation {
                    alert = WindowAlert(
                        title: String(localized: "Não foi possível importar o mural", comment: "Título de erro ao importar um mural"),
                        message: ErrorMessage.message(for: error))
                }
            }
        }
        .alert(alert?.title ?? "", item: $alert) { alert in
            #if DEBUG
            // Aviso do iCloud: o OK o dispensa. Os outros alertas ficam com o botão padrão.
            if let noticeID = alert.noticeID {
                Button("OK") { CloudSyncController.current?.dismissNotice(noticeID) }
            }
            #endif
        } message: { alert in
            Text(alert.message)
        }
        .confirmationDialog(tabs.deletionRequest?.title ?? "", item: $tabs.deletionRequest, titleVisibility: .visible) { request in
            Button(request.confirmTitle, role: request.isDestructive ? .destructive : nil) { delete(request) }
            Button("Cancelar", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
        .onChange(of: tabs.request) { _, _ in consumeRequest() }
        // O popover é do mural da aba: trocar de aba, ou o botão perder o sentido (mural excluído, ainda carregando), o fecha.
        .onChange(of: tabs.selectedID) { _, _ in
            tabs.quickOpen.dismiss()
            #if DEBUG
            tabs.isSharePresented = false
            #endif
            windowToolbar?.closePopover()
        }
        #if DEBUG
        .onChange(of: tabs.canShareSelected) { _, canShare in if !canShare { tabs.isSharePresented = false } }
        // Os avisos de murais que saíram do iCloud usam o alerta da janela, um de cada vez.
        .onChange(of: CloudSyncController.current?.notices, initial: true) { _, _ in presentNextNotice() }
        .onChange(of: alert?.id) { _, id in if id == nil { presentNextNotice() } }
        #endif
        .onChange(of: tabs.snapshot) { _, snapshot in storedTabs = snapshot.storage }
        .onChange(of: tabs.isSidebarVisible) { _, visible in storedSidebar = visible }
        .onChange(of: tabs.nextPackageActionID) { _, id in if id != nil { importPendingPackages() } }
        .onChange(of: alert?.id) { _, id in if id == nil { importPendingPackages() } }
        .onChange(of: hasOtherModalPresented) { _, isPresented in
            if !isPresented { presentPendingHelpSheet() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { notification in
            if let window = notification.object as? NSWindow, window === tabs.window {
                Task { @MainActor in
                    importPendingPackages()
                    presentPendingHelpSheet()
                }
            }
        }
    }

    /// A galeria aparece: sem abas, sempre; com abas, quando a pessoa a liga.
    private var showsGallery: Bool { tabs.tabs.isEmpty || tabs.showsGallery }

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
            if let width = window.contentView?.bounds.width, width > 0 { sidebarFits = Self.fitsSidebar(width: width) }
            let toolbar = WindowToolbar(tabs: tabs, undoState: undoState, remoteContent: remoteContent)
            toolbar.install(in: window)
            windowToolbar = toolbar
            sidebarEdge.onChange = { [weak toolbar] progress in toolbar?.setSidebarProgress(progress) }
            toolbar.setSidebarProgress(sidebarEdge.progress)
            // Nos testes a janela não grava o próprio tamanho nas preferências da pessoa (`NSWindow Frame main-AppWindow-1`).
            if LaunchConfiguration.isUITesting { window.setFrameAutosaveName("") }
            if let width = LaunchConfiguration.testWindowWidth() {
                window.setContentSize(NSSize(width: width, height: window.contentView?.bounds.height ?? 800))
            }
            if tabs.tabs.isEmpty {
                if let snapshot = MuralTabsSnapshot(storage: storedTabs), !snapshot.entries.isEmpty {
                    tabs.restore(snapshot)
                    tabs.isSidebarVisible = storedSidebar
                } else {
                    tabs.isSidebarVisible = true
                }
            }
            consumeRequest()
            // Depois da restauração: abrir uma aba antes dela pularia as abas guardadas, e a próxima gravação as apagaria.
            importPendingPackages()
            #if MURAL_PROFILING && !MURAL_TEST_SUPPORT
            if LaunchConfiguration.usesPerformanceFixture(), tabs.tabs.isEmpty,
                let state = try? await tabs.registry.library.bootstrap(), state.lifecycle == .draft
            {
                tabs.open(.welcomeDraft(state.stableWelcomeID))
                tabs.isSidebarVisible = false
            }
            #endif
        }
    }

    // MARK: Boas-vindas

    /// Na primeira abertura depois da instalação, mostra a tela de boas-vindas. Espera a janela assentar (abas restauradas, avisos
    /// do iCloud) e não aparece por cima de outra folha ou alerta; nesse caso fica para a próxima abertura.
    private func presentWelcomeOnFirstLaunch() async {
        do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
        guard !Task.isCancelled, helpSheet == nil, pendingHelpSheet == nil else { return }
        if WelcomePolicy.shouldPresentOnLaunch(
            defaults: AppearancePreferences.appDefaults,
            isTesting: WelcomePolicy.isRunningTests, isAnotherSheetPresented: hasOtherModalPresented)
        {
            helpSheet = .welcome
        }
    }

    private func requestHelpSheet(_ target: HelpSheet) {
        let transition = HelpSheetTransition.request(
            target, active: helpSheet, hasOtherModal: hasOtherModalPresented)
        helpSheet = transition.active
        pendingHelpSheet = transition.pending
    }

    private func presentPendingHelpSheet() {
        guard helpSheet == nil, !hasOtherModalPresented, tabs.window?.attachedSheet == nil,
            let next = pendingHelpSheet
        else { return }
        pendingHelpSheet = nil
        helpSheet = next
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
            isNewFolderPresented = true
        case .openPackage:
            isPackageImporterPresented = true
        case .tutorial:
            requestHelpSheet(.tutorial)
        #if DEBUG
        case .share(let route):
            // O pedido vale para a aba que estava ativa ao pedir; quem trocou de aba nesse meio-tempo não vê o popover de outro mural.
            tabs.isSharePresented = tabs.selected?.route == route && tabs.canShareSelected
        #endif
        }
    }

    #if DEBUG
    /// Mostra o aviso mais antigo do iCloud quando a janela não tem outro alerta na frente.
    private func presentNextNotice() {
        guard alert == nil, let notice = CloudSyncController.current?.notices.first else { return }
        alert = WindowAlert(title: notice.title, message: notice.message, noticeID: notice.id)
    }
    #endif

    private func createBoard() {
        isNewBoardPresented = false
        let name = boardNameDraft
        Task {
            do {
                try await tabs.createBoard(named: name)
            } catch {
                alert = WindowAlert(
                    title: String(localized: "Não foi possível criar o mural", comment: "Título de erro ao criar um mural"),
                    message: ErrorMessage.message(for: error))
            }
        }
    }

    /// Cria a pasta e a deixa aberta, para os murais arrastados aparecerem nela.
    private func createBoardFolder(name: String, color: TagColor?, icon: BoardFolderIcon?) {
        isNewFolderPresented = false
        guard let organization = tabs.organization else { return }
        Task {
            let folder = await organization.createFolder(named: name, color: color, icon: icon)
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
                alert = WindowAlert(title: request.failureTitle, message: ErrorMessage.message(for: error))
            }
        }
    }

    /// O resultado de abrir um `.buvard` (ou um `.mural` antigo).
    enum PackageOpenOutcome {
        /// O mural já existia neste Mac: a aba dele abriu, sem cópia nova.
        case openedExisting
        case imported(name: String, status: BoardPortableWorkspaceStatus)
        case failed(file: String, error: any Error)
    }

    /// Só troca a aba com a janela livre. Cada lote aguarda a confirmação do anterior.
    private func importPendingPackages() {
        guard role == .primary, let window = tabs.window, window.toolbar === windowToolbar?.toolbar,
            alert == nil, !tabs.isShowingSheet()
        else { return }
        if let notice = tabs.packageNotice {
            tabs.packageNotice = nil
            alert = notice
            return
        }
        guard let batch = tabs.beginPackageBatch() else { return }
        Task {
            var outcomes: [PackageOpenOutcome] = []
            for source in batch.urls {
                outcomes.append(await importPackage(from: source, allowOpenExisting: batch.allowOpenExisting))
            }
            tabs.finishPackageBatch(Self.importAlert(for: outcomes))
            importPendingPackages()
        }
    }

    private func importPackage(from source: URL, allowOpenExisting: Bool) async -> PackageOpenOutcome {
        if allowOpenExisting, await openExistingBoard(forPackageAt: source) { return .openedExisting }
        let library = tabs.registry.library
        do {
            guard let remoteContent else { throw CocoaError(.fileWriteNoPermission) }
            let result = try await MuralPackageImport.importAsCopy(from: source, using: library, consent: remoteContent)
            let name =
                try await library.open(result.route)?.manifest.name
                ?? String(localized: "Mural", comment: "Nome de recuo quando o título de um mural importado não está disponível")
            tabs.open(result.route, title: name)
            tabs.libraryDidChange()
            return .imported(name: name, status: result.workspaceStatus)
        } catch {
            // Uma falha ao reabrir não prova que o pacote sumiu. O bloqueio acompanha o mural até a exclusão.
            return .failed(file: source.deletingPathExtension().lastPathComponent, error: error)
        }
    }

    /// O aviso de um lote: com um arquivo só, o de sempre; com vários, um resumo. `nil` se todos eram murais que já existiam.
    static func importAlert(for outcomes: [PackageOpenOutcome]) -> WindowAlert? {
        var imported: [(name: String, status: BoardPortableWorkspaceStatus)] = []
        var failures: [(file: String, error: any Error)] = []
        for outcome in outcomes {
            switch outcome {
            case .openedExisting: break
            case .imported(let name, let status): imported.append((name, status))
            case .failed(let file, let error): failures.append((file, error))
            }
        }
        let failureTitle = String(localized: "Não foi possível importar o mural", comment: "Título de erro ao importar um mural")
        let successTitle = String(localized: "Importação concluída", comment: "Título de confirmação ao importar um mural")
        switch (imported.count, failures.count) {
        case (0, 0):
            return nil
        case (1, 0):
            return WindowAlert(title: successTitle, message: importMessage(name: imported[0].name, status: imported[0].status))
        case (0, 1) where outcomes.count == 1:
            return WindowAlert(title: failureTitle, message: ErrorMessage.message(for: failures[0].error))
        default:
            var lines: [String] = []
            if imported.count == 1 {
                lines.append(importMessage(name: imported[0].name, status: imported[0].status))
            } else if imported.count > 1 {
                lines.append(
                    String(
                        localized:
                            "\(imported.count) murais importados como cópias internas. Os arquivos originais não serão alterados.",
                        comment: "Confirmação de importação de vários murais; o valor é o número de murais (sempre 2 ou mais)"))
                let fallbacks = imported.filter { if case .loaded = $0.status { false } else { true } }.map(\.name)
                if !fallbacks.isEmpty {
                    let names = fallbacks.formatted(.list(type: .and))
                    lines.append(
                        String(
                            localized:
                                "O estado visual de \(names) não pôde ser lido; a visualização padrão foi usada.",
                            comment:
                                "Aviso, na importação de vários murais, dos que abriram com a visualização padrão; o valor lista os nomes"
                        ))
                }
            }
            if !failures.isEmpty {
                // Um motivo por arquivo: sem ele, a falha de um mural no meio do lote não deixa pista.
                let details = failures.map { "\($0.file): \(ErrorMessage.message(for: $0.error))" }.joined(separator: "\n")
                lines.append(
                    String(
                        localized: "Não foi possível importar:\n\(details)",
                        comment:
                            "Aviso, na importação de vários murais, dos arquivos que falharam; o valor tem uma linha por arquivo, com o nome e o motivo"
                    ))
            }
            let title =
                imported.isEmpty
                ? String(localized: "Não foi possível importar os murais", comment: "Título de erro ao importar vários murais")
                : successTitle
            return WindowAlert(title: title, message: lines.joined(separator: "\n\n"))
        }
    }

    /// O arquivo de um mural que este Mac já tem salvo (a cópia da pasta Buvard do iCloud Drive, por exemplo) abre a aba do mural que
    /// já existe, sem importar uma segunda cópia nem alerta. O id vem do manifesto do pacote.
    /// - Returns: `true` se abriu o mural que já existe.
    private func openExistingBoard(forPackageAt source: URL) async -> Bool {
        let manifest = await SecurityScopedAccess.withAccess(to: [source]) {
            await coordinatedPackageManifest(at: source)
        }
        guard let id = manifest?.id, let existing = try? await tabs.registry.library.open(.saved(id)) else { return false }
        tabs.open(.saved(id), title: existing.manifest.name)
        tabs.showWindow()
        return true
    }

    private static func importMessage(name: String, status: BoardPortableWorkspaceStatus) -> String {
        switch status {
        case .loaded:
            return String(
                localized: "Mural ‘\(name)’ importado como uma cópia interna. O arquivo original não será alterado.",
                comment: "Confirmação de importação de um mural sem avisos sobre o estado visual")
        case .missing:
            return String(
                localized:
                    "Mural ‘\(name)’ importado como uma cópia interna. O arquivo original não será alterado. O estado visual estava ausente; a visualização padrão foi usada.",
                comment: "Confirmação de importação de um mural cujo estado visual estava ausente")
        case .corrupted(let filename):
            return String(
                localized:
                    "Mural ‘\(name)’ importado como uma cópia interna. O arquivo original não será alterado. O estado visual estava corrompido (\(filename)); a visualização padrão foi usada.",
                comment: "Confirmação de importação de um mural cujo estado visual estava corrompido")
        case .futureSchema(let version):
            let versionLabel = String(version)
            return String(
                localized:
                    "Mural ‘\(name)’ importado como uma cópia interna. O arquivo original não será alterado. O estado visual usa uma versão futura (\(versionLabel)); a visualização padrão foi usada.",
                comment:
                    "Confirmação de importação de um mural cujo estado visual usa uma versão futura; primeiro valor: nome do mural; segundo: número da versão do formato"
            )
        }
    }
}

/// Aviso simples da janela (criar ou importar um mural, ou um aviso do iCloud).
struct WindowAlert: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    #if DEBUG
    /// O aviso do iCloud que este alerta mostra; `nil` nos demais.
    var noticeID: UUID?
    #endif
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

/// A folha de "Renomear…" de um mural: o nome de agora, com a mesma regra do nome de mural novo.
private struct BoardRenameSheet: View {
    let request: BoardRenameRequest
    let onCancel: () -> Void
    let onConfirm: (String) -> Void
    @State private var name: String

    init(request: BoardRenameRequest, onCancel: @escaping () -> Void, onConfirm: @escaping (String) -> Void) {
        self.request = request
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _name = State(initialValue: request.name)
    }

    var body: some View {
        NameSheet(
            title: String(localized: "Renomear mural", comment: "Título da folha para renomear um mural"), text: $name,
            actionTitle: "Renomear",
            validate: BoardName.issue(in:), onCancel: onCancel,
            onConfirm: { onConfirm(name) })
    }
}
