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
    /// Larguras medidas dos itens fixos da barra; a faixa de abas ocupa o que sobra.
    @State private var toolbarWidths = ToolbarWidths()
    @State private var isNewBoardPresented = false
    @State private var boardNameDraft = ""
    @State private var isPackageImporterPresented = false
    /// O popover do botão Compartilhar está aberto (pelo botão ou por Arquivo › Compartilhar…).
    @State private var isSharePresented = false
    @State private var isTutorialPresented = false
    @AppStorage(TutorialPreference.showsButtonKey) private var showsTutorialButton = true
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

    /// Os itens opcionais que a barra mostra na largura atual da janela (zoom, tema, info e ajuda). A presença é decidida por
    /// código, e não pelo transbordo do sistema, que não traz de volta o que escondeu.
    @State private var shownOptionals = Set(ToolbarSlot.allCases)

    /// Os itens que a barra deve ter agora, à esquerda e à direita da faixa, na ordem em que aparecem.
    private var leadingSlots: [ToolbarSlot] {
        var slots: [ToolbarSlot] = [.sidebar]
        if shownOptionals.contains(.zoom) { slots.append(.zoom) }
        if shownOptionals.contains(.theme) { slots.append(.theme) }
        return slots + [.favorite, .history]
    }

    private var trailingSlots: [ToolbarSlot] {
        var slots: [ToolbarSlot] = [.panel, .export]
        if shownOptionals.contains(.info) { slots.append(.info) }
        if showsTutorialButton && shownOptionals.contains(.help) { slots.append(.help) }
        if tabs.shareTarget != nil { slots.append(.share) }
        slots.append(.newBoard)
        return slots
    }

    /// Larguras reservadas dos itens presentes: a última medida (mesmo que o item esteja no transbordo agora, para a faixa não
    /// crescer sobre o lugar dele) ou a nominal, antes da primeira medida.
    private func reservedWidths(of slots: [ToolbarSlot]) -> [CGFloat] {
        slots.map { ToolbarLayout.reservedWidth(of: $0, measured: toolbarWidths.lastShownWidth(of: $0)) }
    }

    /// Posição e largura da faixa de abas. Calculadas, e não lidas da geometria, porque a posição lida oscila enquanto a barra
    /// reorganiza os itens e trava a faixa larga demais. Com a barra lateral aberta, as abas começam depois dela (e da linha
    /// divisória), como no Safari.
    private var stripFrame: ToolbarLayout.StripFrame {
        ToolbarLayout.stripFrame(
            windowWidth: windowWidth,
            leading: reservedWidths(of: leadingSlots),
            trailing: reservedWidths(of: trailingSlots),
            sidebarEdge: showsSidebar ? MuralsSidebar.width + 1 + BoardTabStrip.sidebarGap : nil)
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
        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: showsSidebar)
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: {
            windowWidth = $0
        }
        .onChange(of: windowWidth, initial: true) { _, width in
            let updated = ToolbarLayout.optionalSlots(windowWidth: width, current: shownOptionals)
            if updated != shownOptionals { shownOptionals = updated }
        }
        // O mural da frente pode ter tema próprio; sem aba, vale o padrão do app.
        .onChange(of: tabs.selectedThemeName, initial: true) { _, name in ThemeStore.shared.activate(boardTheme: name) }
        .onChange(of: undoManager.map(ObjectIdentifier.init), initial: true) { _, _ in undoState.attach(undoManager) }
        // Os comandos de menu e o miniplayer precisam saber se a barra lateral cabe.
        .onChange(of: sidebarFits, initial: true) { _, fits in tabs.windowFitsSidebar = fits }
        .toolbar(removing: .title)
        .toolbar {
            // Lado esquerdo: cada grupo tem o próprio vidro e os espaços fixos os separam dos vizinhos.
            ToolbarItemGroup(placement: .navigation) {
                Button("Murais", systemImage: "sidebar.left") { tabs.isSidebarVisible.toggle() }
                    .disabled(!tabs.canToggleSidebar)
                    .help(
                        !tabs.canToggleSidebar
                            ? "A janela está estreita demais para mostrar os murais ao lado do mural"
                            : tabs.isSidebarVisible ? "Ocultar os murais (⌃⌘S)" : "Mostrar todos os murais (⌃⌘S)"
                    )
                    .accessibilityIdentifier("murals-sidebar-button")
                    .measuredToolbarWidth(.sidebar, into: $toolbarWidths)
            }
            // O sistema funde os itens vizinhos da esquerda numa cápsula só e o espaço fixo não os separa: os itens
            // novos desenham o próprio vidro, como a faixa de abas. Zoom e tema saem da barra em janela estreita
            // (ver `ToolbarLayout`); a prioridade baixa só vale como reserva.
            if shownOptionals.contains(.zoom) {
                ToolbarItem(placement: .navigation) {
                    CanvasZoomSlider(tabs: tabs)
                        .measuredToolbarWidth(.zoom, into: $toolbarWidths)
                }
                .sharedBackgroundVisibility(.hidden)
                .visibilityPriority(.low)
            }
            if shownOptionals.contains(.theme) {
                ToolbarItem(placement: .navigation) {
                    ThemeToolbarButton(tabs: tabs)
                        .toolbarGlassCapsule()
                        .measuredToolbarWidth(.theme, into: $toolbarWidths)
                }
                .sharedBackgroundVisibility(.hidden)
                .visibilityPriority(.low)
            }
            ToolbarItem(placement: .navigation) {
                FavoriteToolbarButton(tabs: tabs)
                    .toolbarGlassCapsule()
                    .measuredToolbarWidth(.favorite, into: $toolbarWidths)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .navigation) {
                UndoRedoToolbarButtons(state: undoState)
                    .toolbarGlassCapsule()
                    .measuredToolbarWidth(.history, into: $toolbarWidths)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .principal) {
                BoardTabStrip(tabs: tabs, width: stripFrame.stripWidth)
                    .padding(.leading, stripFrame.leadingInset)
            }
            // O vidro do sistema cobriria também o recuo sobre a barra lateral: a faixa desenha o próprio vidro.
            .sharedBackgroundVisibility(.hidden)
            // A faixa tem prioridade acima dos opcionais (baixa) e abaixo de "+" e Compartilhar (alta).
            .visibilityPriority(.automatic)
            ToolbarItem(placement: .primaryAction) {
                Button("Painel de murais", systemImage: "rectangle.on.rectangle") {
                    MenuBarController.shared.presentCentered()
                }
                .help("Abrir o painel de murais")
                .accessibilityIdentifier("toolbar-panel")
                .toolbarGlassCapsule()
                .measuredToolbarWidth(.panel, into: $toolbarWidths)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                ShareExportToolbarMenu(tabs: tabs)
                    .toolbarGlassCapsule()
                    .measuredToolbarWidth(.export, into: $toolbarWidths)
            }
            .sharedBackgroundVisibility(.hidden)
            if shownOptionals.contains(.info) {
                ToolbarItem(placement: .primaryAction) {
                    BoardInfoToolbarButton(tabs: tabs)
                        .toolbarGlassCapsule()
                        .measuredToolbarWidth(.info, into: $toolbarWidths)
                }
                .sharedBackgroundVisibility(.hidden)
                .visibilityPriority(.low)
            }
            if showsTutorialButton && shownOptionals.contains(.help) {
                ToolbarItem(placement: .primaryAction) {
                    TutorialToolbarButton(isPresented: $isTutorialPresented)
                        .toolbarGlassCapsule()
                        .measuredToolbarWidth(.help, into: $toolbarWidths)
                }
                .sharedBackgroundVisibility(.hidden)
                .visibilityPriority(.low)
            }
            // O botão Compartilhar tem a cápsula de vidro própria: o espaço fixo o separa da cápsula do "+".
            if let target = tabs.shareTarget {
                ToolbarItem(placement: .primaryAction) {
                    ShareToolbarControl(tab: target.tab, tabs: tabs, sync: target.sync, isPresented: $isSharePresented)
                        .measuredToolbarWidth(.share, into: $toolbarWidths)
                }
                .visibilityPriority(.high)
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Novo mural", systemImage: "plus", action: tabs.requestNewBoard)
                    .help("Novo mural (⌘N)")
                    .accessibilityIdentifier("new-board-button")
                    .measuredToolbarWidth(.newBoard, into: $toolbarWidths)
            }
            .visibilityPriority(.high)
        }
        .environment(tabs)
        .sheet(isPresented: $isNewBoardPresented) {
            NameSheet(
                title: "Novo mural", text: $boardNameDraft, actionTitle: "Criar", validate: BoardName.issue(in:),
                onCancel: { isNewBoardPresented = false }, onConfirm: createBoard)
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

    private var detail: some View {
        Group {
            if let tab = tabs.selected {
                BoardTabContent(tab: tab, tabs: tabs)
                    .id(tab.id)
            } else {
                ContentUnavailableView {
                    Label("Nenhum mural aberto", systemImage: "rectangle.on.rectangle")
                } description: {
                    Text("Escolha um mural na barra lateral ou crie um novo.")
                } actions: {
                    Button("Novo mural") { tabs.requestNewBoard() }
                }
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

    // MARK: Novo mural e importação

    private func consumeRequest() {
        guard role == .primary, let request = tabs.request else { return }
        tabs.request = nil
        switch request {
        case .newBoard:
            boardNameDraft = ""
            isNewBoardPresented = true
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
