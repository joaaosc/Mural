import MuralEditorKit
import MuralKit
import SwiftUI
import os

@main
struct MuralApp: App {
    /// Segura o ⌘Q até todas as abas de mural gravarem.
    @NSApplicationDelegateAdaptor(MuralAppDelegate.self) private var appDelegate
    @State private var tabs: MuralTabs
    /// O Live Share. Existe com o iCloud de verdade e, só em desenvolvimento, na demonstração (`-uiTesting -liveShareDemo`).
    @State private var liveShare: LiveShareController?
    /// As cópias dos murais na pasta Mural do iCloud Drive. Existe com o entitlement do iCloud Drive; os Ajustes o recebem daqui.
    @State private var driveMirror: DriveMirrorController?
    /// Murais importados de arquivo que ainda não podem buscar prévias e capas na internet.
    @State private var remoteContent: RemoteContentConsent
    /// Favoritos e pastas de murais da barra lateral.
    @State private var organization: LibraryOrganizationModel
    /// O editor de texto: o documento e a janela dele valem para o app inteiro.
    @State private var textEditor = TextEditorSession.shared
    /// A galeria "Colar no mural" do editor de texto.
    @State private var pasteDestination: PasteDestinationModel

    private static let log = Logger(subsystem: "com.joaocosta.Mural", category: "Sincronização")

    init() {
        LaunchConfiguration.preparePerformanceFixtureIfRequested()
        // Nos testes de interface, o mural excluído é apagado em vez de ir para o Lixo de quem roda os testes.
        let discard: @Sendable (URL) throws -> Void
        if LaunchConfiguration.isUITesting {
            discard = { url in try FileManager.default.removeItem(at: url) }
        } else {
            discard = { url in try BoardLibrary.moveToTrash(url) }
        }
        let library = BoardLibrary(rootDirectory: LaunchConfiguration.store().directory, discardPackage: discard)
        let registry = BoardSessionRegistry(library: library)

        // Pastas de prévias de murais que não existem mais (rascunho de exemplo promovido, mural compartilhado que a pessoa deixou).
        // Depois da primeira listagem; quem decide o que sobra é `OrphanPreviews`. Sem listagem, não se apaga nada.
        let previews = LaunchConfiguration.libraryRoot().appendingPathComponent("LinkPreviews", isDirectory: true)
        Task.detached(priority: .utility) {
            guard let listing = try? await library.listReport() else { return }
            // Um pacote ilegível não aparece nas entradas, mas o nome dele é o id do mural: as prévias ficam.
            let unreadable = listing.unreadable.compactMap { UUID(uuidString: ($0.packageName as NSString).deletingPathExtension) }
            let known = Set(listing.entries.map(\.manifest.id.rawValue)).union(unreadable)
            OrphanPreviews.clean(in: previews, keeping: known)
        }

        // Pastas de exportação e de envio (imagem e cópia) esquecidas na pasta temporária do contêiner.
        let temporary = FileManager.default.temporaryDirectory
        Task.detached(priority: .utility) { TemporaryExports.sweep(in: temporary) }

        // As capas da vitrine do painel. Um serviço só para o app inteiro: ele guarda as imagens na memória entre uma
        // abertura do painel e outra. `libraryRoot()` só calcula o endereço; `store()` apagaria a pasta dos testes de
        // interface.
        let coverService = BoardCoverService(
            library: library,
            files: BoardCoverFiles(
                directory: LaunchConfiguration.libraryRoot().appendingPathComponent("BoardCovers", isDirectory: true)),
            liveBoards: {
                OpenBoardSessions.shared.live.compactMap { session in
                    guard !session.isClosed, let model = session.model else { return nil }
                    return LiveBoard(id: session.boardID, model: model, themePalette: session.themePalette)
                }
            },
            linkPreviewFiles: { LinkPreviewFiles(directory: LaunchConfiguration.linkPreviewsDirectory(for: $0)) }
        )

        // A entrega do que foi copiado a um mural escolhido. As abas adotam a sessão que a entrega abriu para
        // um mural fechado: nunca existem duas sessões do mesmo mural. A galeria "Colar no mural…" do editor cola por ela.
        let delivery = BoardDelivery(registry: registry, covers: coverService)
        // "Colar no mural…" do editor de texto abre a galeria de murais; ela lê o documento do editor.
        let destination = PasteDestinationModel(
            library: library, covers: coverService, delivery: delivery, document: TextEditorSession.shared.document)
        _pasteDestination = State(initialValue: destination)
        // O painel da barra de menus e o menu Janela abrem a janela do editor por aqui (`TextEditorSession.openBlank()`).
        TextEditorSession.shared.openWindow = { TextEditorOpener.shared.open() }
        TextEditorSession.shared.onPasteRequested = {
            // A galeria pode estar com o texto que veio do Editor do Mural: volta ao do editor daqui.
            destination.useEditorDocument(TextEditorSession.shared.document)
            // Com a galeria já aberta, os jeitos de colar seguem o texto de agora; fechada, `load()` os recalcula ao abrir.
            destination.refreshKinds()
            PasteDestinationOpener.shared.open()
        }
        // O texto do Editor do Mural (`mural://paste?draft=<id>`) também vai para a galeria. Os rascunhos com mais de um dia saem.
        EditorDraftInbox.shared.destination = destination
        Task.detached(priority: .utility) { EditorOutbox.shared()?.sweep() }
        let tabs = MuralTabs(
            registry: registry,
            makeSession: { route in
                delivery.adoptDetachedSession(for: route) ?? BoardWindowSession(route: route, registry: registry)
            })
        delivery.tabs = tabs
        // "Renomear…" dos menus: o mesmo caminho do nome que chega do iCloud, que serve ao mural aberto e ao fechado.
        tabs.renameBoard = { [delivery] id, name in await delivery.rename(id, to: name) }
        // As miniaturas da barra lateral vêm do mesmo serviço de capas do painel.
        tabs.covers = coverService
        _tabs = State(initialValue: tabs)

        // A permissão fica na raiz da biblioteca, fora dos pacotes: não vai na exportação nem no iCloud. Ao apagar o mural, some junto.
        let remoteContent = RemoteContentConsent(directory: LaunchConfiguration.libraryRoot())
        let organization = LibraryOrganizationModel(directory: LaunchConfiguration.libraryRoot())
        tabs.organization = organization
        tabs.search = LibrarySearchModel(library: library)
        _organization = State(initialValue: organization)
        let clearBoardCaches = tabs.removeBoardCaches
        tabs.removeBoardCaches = { boardID in
            clearBoardCaches(boardID)
            remoteContent.forget(boardID)
            Task { await organization.forget(boardID) }
            // As cópias de segurança do mural excluído vão para o Lixo junto: a pessoa pode desfazer por lá.
            BackupRetention.discardAll(
                of: boardID, in: LaunchConfiguration.libraryRoot().appendingPathComponent("Backups", isDirectory: true),
                discard: discard)
        }
        _remoteContent = State(initialValue: remoteContent)

        // A sincronização com o iCloud. Sem o entitlement de CloudKit e fora dos testes de interface ela fica desligada: nenhum
        // controlador, nenhum motor, e o app se comporta como sempre. O delegado do app (buscar ao ativar) o encontra em `current`.
        // O Live Share depende dela: só existe com ela ligada.
        let cloudMode = LaunchConfiguration.cloudSync()
        var live: LiveShareController?
        var syncController: CloudSyncController?
        if cloudMode != .off {
            // Com o iCloud de verdade, o estado fica na pasta do ambiente desta cópia (desenvolvimento ou produção): as duas cópias
            // não dividem o estado, e os murais acompanhados na outra não vão para o Lixo. Sem a pasta, `Sync`, como sempre foi.
            let location = cloudMode == .cloudKit ? Self.syncLocation() : nil
            let sync: CloudSyncController
            if let location {
                sync = CloudSyncController(mode: cloudMode, registry: registry, delivery: delivery, directory: location.directory)
            } else {
                sync = CloudSyncController(mode: cloudMode, registry: registry, delivery: delivery)
            }
            CloudSyncController.current = sync
            let isOtherEnvironment = location?.isOtherEnvironment ?? false
            Task {
                await sync.start()
                if isOtherEnvironment { await sync.reportBoardsFromAnotherEnvironment() }
            }
            live = Self.makeLiveShare(mode: cloudMode, sync: sync, tabs: tabs)
            syncController = sync
        }
        _liveShare = State(initialValue: live)

        // As cópias dos murais na pasta Mural do iCloud Drive. As gravações locais vêm do controlador do iCloud, as exclusões e a
        // lista de murais, das abas. Sem o entitlement do iCloud Drive (e nos testes) não existe: o app se comporta como sempre.
        var mirror: DriveMirrorController?
        if LaunchConfiguration.mirrorsToICloudDrive() {
            let controller = DriveMirrorController(
                library: library, awaitingFirstFetch: { [weak syncController] in syncController?.boardsAwaitingFirstFetch ?? [] },
                renameBoard: { [weak tabs, delivery] id, name in
                    // Mesmo caminho do nome que chega do iCloud: a sessão do mural (aberto ou não) grava, e a cópia o segue.
                    let renamed = try? await delivery.withSession(for: .saved(id)) { session, _ in
                        await session.rename(to: name)
                        return session.manifestName == name
                    }
                    guard renamed == true else { return false }
                    tabs?.libraryDidChange()
                    return true
                })
            syncController?.onLocalSave = { controller.boardChanged($0) }
            tabs.onBoardDeletedByUser = { controller.boardDeletedByUser($0) }
            tabs.onLibraryChanged = { controller.libraryChanged() }
            controller.start()
            mirror = controller
        }
        _driveMirror = State(initialValue: mirror)

        // O painel de vidro que o ícone da barra de menus abre. O conteúdo é montado a cada apresentação, com um modelo
        // novo: a lista e o mural do centro nascem do instante em que o painel abre.
        MenuBarController.shared.install { _ in
            let model = MenuBarPanelModel(
                library: library, covers: coverService, activeBoard: { tabs.selected?.boardID })
            return GlassHostingView(
                rootView: MenuBarPanelView(
                    tabs: tabs,
                    model: model,
                    playback: .shared,
                    close: { MenuBarController.shared.dismiss() },
                    resize: { MenuBarController.shared.fitToContent() },
                    moved: { MenuBarController.shared.panelWasMoved() }
                )
                .panelGlassSurface()
            )
        }
        // O atalho global abre e fecha o mesmo painel. Fica pronto antes de o coordenador do ícone decidir a dona, que é
        // quem o registra.
        PanelHotKeyCenter.shared.start { MenuBarController.shared.toggleFromShortcut() }
        // Com duas cópias abertas (a instalada e uma de desenvolvimento ou de teste), só uma mostra o ícone (e responde ao
        // atalho); a outra assume quando ela fecha.
        MenuBarIconCoordinator.shared.start()
    }

    /// A pasta do estado de sincronização do ambiente desta cópia (`SyncLocation`) e se ela é a do outro ambiente. `nil` se a marca não
    /// pôde ser lida nem gravada: o controlador usa então `Sync`, como antes da separação.
    private static func syncLocation() -> (directory: URL, isOtherEnvironment: Bool)? {
        do {
            return try SyncLocation.resolve(root: LaunchConfiguration.libraryRoot(), environment: CloudAvailability.currentEnvironment)
        } catch {
            log.error("Pasta do estado por ambiente não resolvida: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// O Live Share do app. Com o iCloud de verdade, passa a receber as sessões do SharePlay. No iCloud falso dos testes de interface
    /// só existe na demonstração (`-liveShareDemo`, só em desenvolvimento), que começa sem chamada do FaceTime e não escuta o sistema.
    /// Sem iCloud, não existe.
    private static func makeLiveShare(mode: CloudSyncMode, sync: CloudSyncController, tabs: MuralTabs) -> LiveShareController? {
        switch mode {
        case .off:
            return nil
        case .cloudKit:
            let live = LiveShareController(sync: sync, tabs: tabs)
            live.listen()
            return live
        case .inMemory:
            #if DEBUG
            guard LaunchConfiguration.isLiveShareDemo() else { return nil }
            let demo = LiveShareDemoStarter(tabs: tabs)
            let live = LiveShareController(sync: sync, tabs: tabs, starter: demo)
            demo.controller = live
            return live
            #else
            return nil
            #endif
        }
    }

    var body: some Scene {
        // Uma janela só, com as abas dentro dela. `WindowGroup`, e não `Window`: com `Window` como cena
        // principal, o app sairia ao fechar a janela.
        WindowGroup(id: MuralWindowView.sceneID) {
            MuralWindowView(tabs: tabs)
                .environment(remoteContent)
                .environment(organization)
                // O Live Share para as telas que o leem; `nil` sem ele.
                .environment(liveShare)
                // Material fino do sistema atrás de tudo: o mural deixa ver o que está atrás da janela, como
                // vidro, e acompanha a janela ativa ou inativa. O mural e as páginas o cobrem em parte (`SurfaceFill`).
                .containerBackground(Material.thin, for: .window)
        }
        // A janela não abre sozinha no lançamento (a restauração do macOS continua): quem a abre é o delegate, que sabe se
        // o app foi aberto pelo início de sessão, quando ele fica só na barra de menus.
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(LaunchConfiguration.restoresWindows ? .automatic : .disabled)
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1240, height: 800)
        .windowResizability(.contentMinSize)
        // Em tela pequena, o tamanho inicial é limitado à área visível; em tela grande fica 1240×800.
        .defaultWindowPlacement { _, context in
            let visible = context.defaultDisplay.visibleRect
            return WindowPlacement(size: CGSize(width: min(1240, visible.width), height: min(800, visible.height)))
        }
        .commands {
            MuralCommands(tabs: tabs)
        }

        // O editor de texto: uma janela auxiliar, uma só. Abre pelo menu Visualizar e pelo painel da barra de menus
        // (`TextEditorOpener`), e fecha com os controles padrão (com texto, pergunta antes).
        Window("Editor de texto", id: TextEditorWindow.sceneID) {
            TextEditorView(session: textEditor)
                // A tira dos cartões, a busca de música e os lembretes do Mural.
                .environment(\.editorServices, MuralEditorServices.shared)
                // Negrito e itálico do menu Formatar, o mesmo das notas.
                .focusedSceneValue(\.markdownFormatting, MarkdownFormattingAction(apply: textEditor.document.applyEmphasis))
        }
        .defaultSize(width: 720, height: 520)
        .windowResizability(.contentSize)
        // O editor nunca volta sozinho (depois de uma queda, por exemplo): um editor vazio restaurado contaria como janela aberta
        // e impediria a abertura da janela dos murais no lançamento.
        .restorationBehavior(.disabled)

        // A galeria de murais do "Colar no mural…": tamanho fixo, nunca volta sozinha e fecha sem perguntar.
        Window("Colar no Mural", id: PasteDestinationWindow.sceneID) {
            PasteDestinationView(model: pasteDestination, onNewBoard: { tabs.requestNewBoard() })
        }
        .windowResizability(.contentSize)
        .restorationBehavior(.disabled)

        // Mural › Ajustes… (⌘,) e a engrenagem do painel da barra de menus abrem esta janela.
        Settings {
            MuralSettingsView(driveMirror: driveMirror)
        }
    }
}
