import AppKit
import MuralKit
import MusicKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Host de uma cena de mural. O estado de navegação vive na sessão da janela,
/// nunca em estado global ou num `@State` compartilhado entre cenas.
struct RootView: View {
    let session: BoardWindowSession

    var body: some View {
        if let model = session.model {
            LoadedRootView(session: session, model: model)
        } else if let error = session.error {
            ContentUnavailableView("Mural indisponível", systemImage: "exclamationmark.triangle", description: Text(error))
        } else {
            ProgressView("Abrindo mural…")
        }
    }
}

/// Empilha os três níveis (mural → pasta → item) num único ZStack, para que cada
/// nível cresça a partir do cartão clicado, e recebe ⌘V, arrastar e importar.
private struct LoadedRootView: View {
    @Bindable var session: BoardWindowSession
    let model: BoardModel
    /// Criado uma vez por sessão: a pasta das prévias não muda enquanto o mural está aberto.
    @State private var linkPreviewFiles: LinkPreviewFiles
    /// Altura da barra da janela sobre o mural, medida para recuar a barra de rolagem do canvas.
    @State private var toolbarInset: CGFloat = 0
    /// Largura da área do mural e das páginas, e a borda de baixo da pílula de zoom (em coordenadas da janela): com o painel de
    /// leitura aberto, decidem se a pílula cabe ao lado dele (`zoomPillFitsBesidePanel`).
    @State private var contentWidth: CGFloat = 0
    @State private var zoomPillBottom: CGFloat = 0
    /// O ajuste "Dobrar parágrafos longos nas notas", lido aqui, uma vez por janela, e passado pelo ambiente aos cartões e páginas.
    @AppStorage(FocusedBoardActions.foldsNoteParagraphsKey) private var foldsNoteParagraphs = true

    init(session: BoardWindowSession, model: BoardModel) {
        self.session = session
        self.model = model
        let directory = LaunchConfiguration.linkPreviewsDirectory(for: session.boardID)
        _linkPreviewFiles = State(initialValue: LinkPreviewFiles(directory: directory))
    }

    @State private var isFolderInfoPresented = false
    @State private var pendingMarkdown: [BoardWindowSession.MarkdownFile] = []
    @State private var isRenamePresented = false
    @State private var boardNameDraft = ""
    @State private var isNewFolderPresented = false
    /// A folha de Lembretes, com o destino de quando abriu.
    @State private var reminderRequest: ReminderPickerRequest?
    /// A folha de múltiplos links, com o destino (pasta e âncora) capturado ao abrir.
    @State private var addLinksRequest: AddLinksRequest?
    @State private var isPhotoPickerPresented = false
    /// App da Apple escolhido em "Apps…": a folha dele abre com o destino de agora.
    @State private var appSourceRequest: AppSourceRequest?
    /// "Escolher arquivo…" do Gravador: o painel de arquivos só abre quando a folha termina de fechar.
    @State private var pendingAudioImport: AppSourceRequest?
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var freeTextEditor: BoardFreeTextEditorRequest?
    @State private var folderNameDraft = ""
    /// Cartão esperando o nome novo (Renomear… no menu dele).
    @State private var renamingCard: CardRenameRequest?
    @State private var cardNameDraft = ""
    /// Cartão esperando uma legenda nova (Adicionar/Editar legenda… no menu dele).
    @State private var captioningCard: CardCaptionRequest?
    @State private var taggingCard: CardTagsRequest?
    @State private var cardTagsDraft: [String] = []
    @State private var cardCaptionDraft = ""
    @State private var isConfirmingSelectionDelete = false
    /// Espera curta antes de abrir o seletor ao segurar ⌘: some se o ⌘ era de um atalho.
    @State private var commandHoldTask: Task<Void, Never>?
    @State private var linkPreviewCoordinator: LinkPreviewCoordinator?
    /// Zoom da página aberta (texto, foto ou PDF): o menu Visualizar e a pílula do alto da página agem nele.
    @State private var detailZoom = DetailZoomController()
    /// Painel de leitura da página de PDF (sumário, busca e duas páginas): o menu Visualizar, a pílula do alto da página e o painel
    /// agem nele.
    @State private var readingTools = ReadingTools()
    /// A escala do texto gravada; quando outra janela a muda, esta acompanha.
    @AppStorage(DetailZoomController.textScaleKey) private var storedTextScale = 1.0
    @FocusState private var isCanvasFocused: Bool
    @Namespace private var heroNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.visualEffectsLevel) private var effectsLevel
    /// As abas da janela: novo mural, importação e rascunho promovido passam por elas.
    @Environment(MuralTabs.self) private var tabs: MuralTabs?
    /// Quais murais importados de arquivo ainda não podem buscar na internet; `nil` fora do app.
    @Environment(RemoteContentConsent.self) private var consent: RemoteContentConsent?
    @Environment(\.undoManager) private var undoManager

    /// O mural veio de um arquivo e a pessoa ainda não permitiu buscas na internet.
    private var trustEnvironment: BoardTrustEnvironment {
        let imported = LaunchConfiguration.treatsBoardsAsImported || (consent?.isImported(session.boardID) ?? false)
        return BoardTrustEnvironment(
            consentBlocked: isRemoteContentBlocked, isOwnBoard: session.isOwnBoard(imported: imported))
    }

    private var isRemoteContentBlocked: Bool { consent?.isBlocked(session.boardID) ?? false }

    private var path: [Destination] { session.path }
    private var filter: BoardFilter? { session.filter }

    private var hero: HeroContext {
        HeroContext(namespace: heroNamespace, isEnabled: !reduceMotion, presented: Set(path.map(\.id)))
    }

    /// Pasta aberta no topo da pilha: é onde o conteúdo colado entra.
    private var currentFolderID: UUID? {
        for destination in path.reversed() {
            if case .collection(let id) = destination { return id }
        }
        return nil
    }

    /// Pasta ou cartão aberto, como subtítulo da janela (ex.: "Viagem › Hotel").
    private var breadcrumb: String {
        path.compactMap { model.item(id: $0.id)?.title }.joined(separator: " › ")
    }

    private var navigationAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.45)
    }

    private var importAnimation: Animation? {
        reduceMotion ? nil : .smooth
    }

    private var errorTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }

    var body: some View {
        #if DEBUG
        let _ = RootView.noteLoadedEvaluation()
        #endif
        withSystemSync(withDialogs(withSelection(withDetailZoom(boardContent))))
            .environment(\.boardActions, session.actions)
            .environment(\.systemProviders, SystemProviders(reminders: session.reminders, calendar: session.calendar))
            .environment(\.foldsNoteParagraphs, foldsNoteParagraphs)
            .musicSubscriptionOffer(
                isPresented: musicOfferBinding,
                options: MusicSubscriptionOffer.Options(
                    messageIdentifier: .playMusic,
                    itemID: session.musicPlayback.offer?.catalogID.map { MusicItemID($0) })
            )
            .background { SaveCopyExporter(session: session) }
            .background {
                WindowLifecycleObserver(onAttach: { [weak session] window in
                    session?.fileExport.window = window
                    session?.fileExport.onFailure = { [weak session] in session?.notice = $0 }
                }) {}
                // Outro mural na mesma aba é outra sessão, que também precisa saber a janela.
                .id(ObjectIdentifier(session))
            }
    }

    /// O mural livre, com tudo o que os cartões chamam.
    private var canvas: some View {
        canvasView.environment(session.moments).environment(session.spotlight).environment(session.connectorGlint)
    }

    private var canvasView: some View {
        BoardCanvasView(
            model: model,
            hero: hero,
            filter: filter,
            colorFilter: session.colorFilter,
            zoom: session.zoom,
            onOpen: open,
            boardID: session.boardID,
            // Identidade da apresentação, não a geração do autosave.
            generation: session.presentationGeneration,
            // Chamado a cada quadro de rolagem: só conduz a restauração e nota resize.
            // A posição é gravada em `.idle`, no assentamento do zoom e após resize.
            onCanvasGeometryReady: { boardID, generation, metrics in
                session.restoreCanvas(boardID: boardID, generation: generation, metrics: metrics)
            },
            onCanvasChange: { boardID, generation, state in
                session.recordCanvas(boardID: boardID, generation: generation, state: state)
            },
            onDelete: session.delete,
            onMoveToBoard: session.moveToBoard,
            onMoveIntoFolder: session.moveIntoFolder,
            onSetColorTag: { session.setColorTag($1, for: $0) },
            onToggleReminder: toggleReminder,
            onToggleMusic: toggleMusic,
            musicPhase: session.musicPhase(of:),
            onMove: session.move,
            onMoveGroup: session.moveGroup,
            onMoveGroupIntoFolder: session.moveGroupIntoFolder,
            onResize: session.resize,
            onResizeFrame: session.resize,
            onFreeTextEdit: beginEditingFreeText,
            onFreeTextMove: session.moveFreeText,
            onFreeTextResize: session.resizeFreeText,
            onFreeTextResizeFrame: session.resizeFreeText,
            onFreeTextDelete: session.deleteFreeText,
            onFreeTextAlign: session.setFreeTextAlignment,
            onRename: beginRenameCard,
            onEditCaption: beginEditingCaption,
            onEditTags: beginEditingTags,
            selection: canvasSelection,
            backgroundMenu: backgroundMenu,
            inkTools: session.canDraw ? session.ink : nil,
            onAddStroke: session.addStroke,
            onRemoveStrokes: session.removeStrokes,
            connectors: path.isEmpty ? ConnectorActions(session: session) : nil
        )
        #if MURAL_PROFILING && !MURAL_TEST_SUPPORT
        .onChange(of: session.restorationPhase == .ready && session.zoom.isInteractive, initial: true) { _, ready in
            guard ready, LaunchConfiguration.usesPerformanceFixture() else { return }
            let receipt = "MuralPerformanceTests pid=\(ProcessInfo.processInfo.processIdentifier) items=\(model.board.items.count)\n"
            FileHandle.standardOutput.write(Data(receipt.utf8))
        }
        #endif
    }

    /// O mural, os níveis abertos e o que age sobre eles. Folhas e avisos ficam em
    /// `withDialogs`: numa cadeia só, o compilador não checava os tipos a tempo.
    @ViewBuilder
    private var boardContent: some View {
        ZStack {
            // Níveis cobertos não recebem cliques nem aparecem para a leitura de tela.
            // O mural fica na área segura: o `ScrollView` dele rola por baixo da barra da janela e da lista de murais e as recebe
            // como recuos (as contas dele valem na área útil, `CanvasZoomController.usableRect`). Um cartão sob elas não recebe
            // clique: a barra e a lista ficam por cima.
            backgroundCanvas

            ForEach(Array(path.enumerated()), id: \.element.id) { index, destination in
                destinationLayer(destination, index: index)
                    // As páginas abertas passam por baixo da barra da janela, como antes, e começam à direita da lista.
                    .ignoresSafeArea(edges: .vertical)
            }
        }
        .environment(\.linkPreviewFiles, linkPreviewFiles)
        .environment(\.linkPreviewCoordinator, linkPreviewCoordinator)
        .modifier(trustEnvironment)
        .environment(\.canvasIndicatorTopInset, toolbarInset)
        .environment(detailZoom)
        .environment(readingTools)
        .modifier(TagColorsProvider(organization: tabs?.organization))
        // A altura da barra da janela: um fundo vazio que passa por baixo dela a enxerga como área segura de cima (≈ 52 pt com a
        // barra de título escondida). Medido depois do `ignoresSafeArea`; dentro de um nó que a ignora, a medida daria 0.
        .background {
            Color.clear
                .ignoresSafeArea(edges: .top)
                .onGeometryChange(for: CGFloat.self) {
                    $0.safeAreaInsets.top
                } action: {
                    toolbarInset = $0
                }
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width
                } action: {
                    contentWidth = $0
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .navigationTitle(session.title)
        .navigationSubtitle(breadcrumb)
        .focusedSceneValue(session.restorationPhase == .ready ? session.actions : nil)
        // O mural é focável para receber Esc e ⌘V, sem anel próprio. Fica antes das barras: o `focusEffectDisabled` vale para
        // tudo o que está dentro dele, então as barras, fora dele, mantêm o anel do sistema com o Teclado Completo.
        .focusable()
        .focusEffectDisabled()
        .focused($isCanvasFocused)
        .overlay(alignment: .topLeading) {
            FloatingToolbar(
                level: NavigationLevel(path: path), onBack: goBack,
                filter: Binding(get: { session.filter }, set: { session.setNavigation(path: session.path, filter: $0) }),
                colorFilter: $session.colorFilter,
                onBackButtonWidthChange: { detailZoom.updateBackButtonWidth($0) }
            )
            .padding(12)
            .containerCornerOffset(.top)
            .disabled(session.restorationPhase != .ready)
            .zIndex(100)
        }
        .overlay(alignment: .topTrailing) {
            topTrailingOverlay
                .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: detailZoom.target)
        }
        .overlay(alignment: .bottom) {
            // O aviso da ferramenta de desenho fica logo acima da barra de criar, longe do minimapa (canto de baixo à direita).
            // Sem espaçamento na pilha: o aviso traz o próprio vão, e sem ferramenta ligada ele fica vazio e não empurra a barra.
            // As duas superfícies de vidro vizinhas (o aviso e a barra) num contêiner só: o sistema as desenha juntas. Espaçamento 0:
            // nunca se fundem (há 8 pt entre elas) e não há `glassEffectID`, que trocaria o quadro de acessibilidade dos botões.
            GlassEffectContainer(spacing: 0) {
                VStack(spacing: 0) {
                    if session.canDraw { InkStatusHint(ink: session.ink) }
                    bottomBar
                }
            }
        }
        .overlay {
            restorationOverlay
        }
        // Um só contêiner para os avisos do topo: empilhados, nunca se sobrepõem.
        .overlay(alignment: .top) {
            GlassEffectContainer(spacing: 8) {
                VStack(spacing: 8) {
                    errorBanner
                    EditStatusBanner(session: session, model: model)
                    remoteContentBanner
                }
            }
            .padding(12)
            .containerCornerOffset(.top)
        }
        .onAppear { isCanvasFocused = true }
        // Uma forma acabou de ficar nas alças: o teclado vem para o mural, para Return, Esc e ⌫ chegarem a ela mesmo que a
        // ferramenta tenha sido escolhida na barra lateral (que pode ter ficado com o teclado).
        .onChange(of: session.ink.hasPendingShape) { _, pending in
            if pending, !isCanvasFocused { isCanvasFocused = true }
        }
        // O mural perdeu o teclado (um campo de texto, a barra lateral): a forma nas alças é concluída, porque Return e ⌫ não
        // chegariam mais a ela. O pedido de foco logo abaixo (e o painel Desenhar, a cada clique) tira e devolve o teclado num
        // instante: só a perda que continua depois desse instante conclui.
        .onChange(of: isCanvasFocused) { _, isFocused in
            guard !isFocused, session.ink.hasPendingShape else { return }
            Task { @MainActor in
                guard session.ink.hasPendingShape, !isCanvasFocused else { return }
                session.ink.concludePendingShape()
            }
        }
        // Depois de escolher o mural na barra lateral, o teclado volta para ele (⌘V, Esc).
        .onChange(of: tabs?.boardFocusRequest) { _, _ in
            // Já marcado como focado, o SwiftUI não tiraria o teclado da lista: desliga e liga de novo.
            isCanvasFocused = false
            Task { @MainActor in isCanvasFocused = true }
        }
        .onKeyPress(.escape) { handleEscape() }
        .inkDialogs(session)
        .onPasteCommand(of: PasteboardImporter.acceptedTypes + MusicPasteboardReader.pasteTypes + ContactVCardReader.pasteTypes) { _ in
            handlePaste()
        }
        .dropDestination(for: URL.self) { urls, location in
            handleDrop(urls: urls, location: location)
        }
        .onDrop(
            of: MusicDropDelegate.acceptedTypeIdentifiers,
            delegate: MusicDropDelegate(
                receive: { drafts, location in handleMusicDrop(drafts, location: location) },
                receiveAudio: { providers, location in handleAudioDrop(providers, location: location) })
        )
        .fileImporter(
            isPresented: $session.isImporterPresented,
            allowedContentTypes: session.importContentTypes,
            allowsMultipleSelection: true
        ) { result in
            importFilesResult(result)
        }
        .photosPicker(
            isPresented: $isPhotoPickerPresented,
            selection: $selectedPhotoItems,
            matching: .any(of: [.images, .videos]),
            preferredItemEncoding: .current
        )
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            selectedPhotoItems = []
            session.startPhotoImport(items, animation: importAnimation)
        }
        .onChange(of: session.actions.request) { _, request in
            guard let request else { return }
            session.actions.request = nil
            handle(request)
        }
        .onChange(of: model.boardRevision) { _, _ in
            session.captureBoardIfNeeded()
        }
        // O editor que tinha o foco sai de cena: o foco volta para o mural, onde ⌘V e Esc agem.
        .onChange(of: session.editingItemID) { _, editingItemID in
            restoreCanvasFocus(afterEditing: editingItemID)
        }
        // Desfazer e refazer do menu Editar agem pela sessão: ela registra cada alteração no desfazer desta janela.
        .onChange(of: undoManager, initial: true) { _, manager in connectUndo(manager) }
        .onChange(of: reduceMotion) { _, _ in connectUndo(undoManager) }
        .task {
            setupPreviewCoordinators()
        }
        // Revogar o consentimento do mural interrompe as buscas de prévias e para o Apple Music; a memória, quem expurga é `RemoteContentConsent`.
        .onChange(of: isRemoteContentBlocked) { _, blocked in
            if blocked {
                linkPreviewCoordinator?.cancelAll()
                session.musicPlayback.stop(boardID: session.boardID)
            }
        }
        .onDisappear {
            commandHoldTask?.cancel()
            commandHoldTask = nil
            session.isCommandSelecting = false
            // O painel de cores do sistema não pode continuar mirando a caixa de ferramentas de um mural que saiu da janela.
            InkColorPanel.shared.detach(from: session.ink)
            linkPreviewCoordinator?.cancelAll()
        }
    }

    private var backgroundCanvas: some View {
        // Sem faixa sob a barra da janela: os cartões passam por baixo e só o vidro dos grupos os desfoca (o efeito de borda do
        // sistema não desenha nada neste macOS, e um material fosco ali esconderia a refração).
        canvas
            .overlay { emptyBoardHint }
            // Com "Reduzir transparência" os grupos da barra ficam opacos e os cartões apareceriam nítidos entre eles: a cor do mural
            // sob a barra, por baixo das páginas abertas.
            .overlay(alignment: .top) { ReducedTransparencyBarBackdrop(inset: toolbarInset) }
            // O minimapa mora aqui, e não na cadeia de `boardContent`, que já é longa para o verificador de tipos do compilador.
            // Só aparece com o mural na frente e a posição restaurada; ele mesmo decide se o mural passa da janela.
            .overlay(alignment: .bottomTrailing) {
                MinimapOverlay(
                    model: model, zoom: session.zoom,
                    isAvailable: path.isEmpty && session.restorationPhase == .ready,
                    clearsCreationBar: session.acceptsNewContent)
            }
            .allowsHitTesting(path.isEmpty && session.restorationPhase == .ready)
            .accessibilityHidden(!path.isEmpty || session.restorationPhase != .ready)
            // Uma transformação só no contêiner do mural, com os valores trocados no mesmo ramo: por cartão custaria uma camada
            // para cada um, e um `if` aqui recriaria o mural inteiro a cada pasta aberta.
            .depthScale(isMuralReceded ? FolderDepth.recededScale : 1)
            .opacity(isMuralReceded ? FolderDepth.recededOpacity : 1)
    }

    /// Atrás de uma pasta aberta o mural recua (`FolderDepth`): quem decide é o primeiro nível aberto, o que está logo à frente dele.
    private var isMuralReceded: Bool {
        FolderDepth.applies(to: path.first, level: effectsLevel, reduceMotion: reduceMotion)
    }

    /// Dica do mural sem nada. Só desenha: não intercepta colar, soltar, o menu do fundo nem o arrasto do mural.
    @ViewBuilder
    private var emptyBoardHint: some View {
        // Um mural só com tinta ou só com diagrama não é vazio: a dica cobriria o desenho.
        if session.restorationPhase == .ready, model.board.items.isEmpty, model.freeTexts.isEmpty, model.board.ink.isEmpty,
            model.board.diagrams.isEmpty
        {
            ContentUnavailableView {
                Label("Mural vazio", systemImage: "photo.on.rectangle.angled")
            } description: {
                if let message = RootView.emptyBoardMessage(
                    acceptsNewContent: session.acceptsNewContent, isAwaitingCloud: session.isAwaitingCloud,
                    isReadOnly: model.isReadOnly)
                {
                    Text(message)
                }
            }
            .allowsHitTesting(false)
        }
    }

    /// Colar e soltar ficam parados num mural que não se edita; a pessoa merece saber o motivo.
    private func explainRefusalIfNeeded() {
        if let message = session.editRefusalMessage { model.lastError = message }
    }

    @ViewBuilder
    private var errorBanner: some View {
        let modelError = model.lastError
        if let message = modelError ?? session.error {
            HStack(spacing: 8) {
                // O botão só aparece quando o erro mostrado tem uma saída: repetir a gravação ou abrir os Ajustes.
                let isSaveFailure = modelError == nil && session.autosaveFailed
                let opensMediaSettings = modelError == MusicPlayback.accessOffMessage
                ErrorBanner(
                    message: message,
                    actionTitle: isSaveFailure
                        ? String(localized: "Tentar gravar novamente")
                        : (opensMediaSettings ? String(localized: "Abrir Ajustes do Sistema") : nil),
                    action: isSaveFailure
                        ? { session.retryFlush() } : (opensMediaSettings ? { SystemSettingsPane.media.open() } : nil)
                ) {
                    if modelError != nil {
                        model.lastError = nil
                    } else {
                        session.dismissError()
                    }
                }
                if session.draftTextToCopy != nil { copyDraftButton }
            }
            .transition(errorTransition)
        } else if session.draftTextToCopy != nil {
            copyDraftButton
                .transition(errorTransition)
        }
    }

    private var copyDraftButton: some View {
        Button("Copiar rascunhos", systemImage: "doc.on.doc", action: copyRetainedDraft)
            .buttonStyle(.glass)
            .help("Copiar os rascunhos mantidos nesta janela")
    }

    private func copyRetainedDraft() {
        guard let text = session.draftTextToCopy else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @ViewBuilder
    private var topTrailingOverlay: some View {
        if case .collection(let id)? = path.last, let folder = model.item(id: id) {
            FolderInfoButton(folder: folder, children: model.children(of: id), isPresented: $isFolderInfoPresented)
                .padding(12)
                .containerCornerOffset(.top)
        } else if case .item? = path.last, detailZoom.target != .none {
            // Some quando a página não tem o que ampliar (link, vídeo, música, post-it parado).
            DetailZoomPill(zoom: detailZoom, reading: readingTools)
                .padding(12)
                // Com o painel de leitura aberto, a página recua e a pílula acompanha a borda dela; numa janela estreita, em que ela
                // passaria da borda esquerda, fica no canto e o painel começa abaixo dela (`readingPanelTopInset`).
                .padding(
                    .trailing,
                    hasReadingPanel && readingTools.isPanelOpen && zoomPillFitsBesidePanel ? ReadingPanel.width : 0
                )
                .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: readingTools.isPanelOpen)
                .containerCornerOffset(.top)
                .onGeometryChange(for: CGFloat.self) {
                    $0.frame(in: .global).maxY
                } action: {
                    zoomPillBottom = $0
                }
                .disabled(session.restorationPhase != .ready)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var restorationOverlay: some View {
        if session.restorationPhase != .ready {
            ProgressView("Restaurando mural…")
                .padding(20)
                .glassEffect(.regular, in: .rect(cornerRadius: 16))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Restaurando mural")
        }
    }

    /// As buscas de links, músicas, Tempo e Mapas de um mural vindo de fora esperam a permissão.
    @ViewBuilder
    private var remoteContentBanner: some View {
        if isRemoteContentBlocked, RemoteContentConsent.containsWebContent(model.board) {
            HStack(spacing: 12) {
                Image(systemName: "network.badge.shield.half.filled")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(remoteContentQuestion)
                    .font(.callout)
                Button("Carregar") { consent?.allow(session.boardID) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Carregar conteúdo da web")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .contain)
            .accessibilityLabel(remoteContentQuestion)
            .onAppear { AccessibilityNotification.Announcement(remoteContentQuestion).post() }
        }
    }

    /// A pergunta da faixa: o mural de outra pessoa (convite do iCloud) não veio de um arquivo.
    private var remoteContentQuestion: String {
        session.cloud?.database == .shared
            ? String(localized: "Este mural foi compartilhado com você. Carregar conteúdo da web?")
            : String(localized: "Este mural veio de um arquivo. Carregar conteúdo da web?")
    }

    private func setupPreviewCoordinators() {
        session.exportConsent = consent
        let files = linkPreviewFiles
        if linkPreviewCoordinator == nil {
            linkPreviewCoordinator = LinkPreviewCoordinator(
                model: model, files: files, fetcher: LaunchConfiguration.linkPreviewFetcher(),
                isAllowed: { [consent, boardID = session.boardID] in !(consent?.isBlocked(boardID) ?? false) })
        }
    }

    private func restoreCanvasFocus(afterEditing itemID: UUID?) {
        if itemID == nil { isCanvasFocused = true }
    }

    private func handleDrop(urls: [URL], location: CGPoint) -> Bool {
        guard session.acceptsNewContent else {
            explainRefusalIfNeeded()
            return false
        }
        // Com outra importação em andamento os arquivos são recusados (com o aviso); links, música e apps soltos junto seguem.
        let files = session.droppedFilesAccepted(urls.filter(\.isFileURL))
        let folder = currentFolderID
        let animation = importAnimation
        let anchor = session.dropAnchor(localPoint: location)
        if !files.isEmpty {
            Task { await session.importPasted(.files(files), into: folder, anchor: anchor, animation: animation) }
        }
        let remote = urls.filter { !$0.isFileURL }
        let music = remote.compactMap { AppleMusicLink.snapshot(from: $0, title: nil).map { MusicDraft(snapshot: $0) } }
        if !music.isEmpty { importMusic(music, into: folder, anchor: anchor, animation: animation) }
        // Link de Atalhos, Mapas, Calendário ou Tempo: cartão de app (o Notas não cria cartão).
        var seen = Set<String>()
        let untitledBooks = Set(remote.filter(AppLinkClassifier.isUntitledOpenLibraryBook))
        let apps = remote.filter { !untitledBooks.contains($0) }.compactMap { AppLinkClassifier.classify($0) }
            .filter { $0.app != .notes && seen.insert($0.snapshot.dedupeKey).inserted }
        if !apps.isEmpty { session.importAppLinks(apps, into: folder, at: anchor, animation: animation) }
        for url in untitledBooks {
            withAnimation(animation) { session.importPastedText(url.absoluteString, into: folder, at: anchor) }
        }
        return !files.isEmpty || !music.isEmpty || !apps.isEmpty || !untitledBooks.isEmpty
    }

    private func handleMusicDrop(_ drafts: [MusicDraft], location: CGPoint) -> Bool {
        guard session.acceptsNewContent, !drafts.isEmpty else {
            if !drafts.isEmpty { explainRefusalIfNeeded() }
            return false
        }
        importMusic(
            drafts, into: currentFolderID, anchor: session.dropAnchor(localPoint: location), animation: importAnimation)
        return true
    }

    /// Gravação arrastada do Gravador: o arquivo vem da promessa, é copiado para a pasta de passagem e importado.
    private func handleAudioDrop(_ providers: [NSItemProvider], location: CGPoint) -> Bool {
        guard session.acceptsNewContent else {
            explainRefusalIfNeeded()
            return false
        }
        let folder = currentFolderID
        let animation = importAnimation
        let anchor = session.dropAnchor(localPoint: location)
        Task {
            let outcome = await PromisedAudioReceiver.receive(providers) { urls in
                await session.importPasted(.files(urls), into: folder, anchor: anchor, animation: animation)
            }
            if case .failed(let message?) = outcome { AccessibilityNotification.Announcement(message).post() }
        }
        return true
    }

    private func handlePaste() {
        // Vem antes da guarda, que é do que viraria cartão novo: na página da nota, a imagem entra no corpo.
        if let noteID = session.noteAcceptingPastedImages, let pieces = NoteImagePaste.read(from: .general) {
            Task { await session.appendImages(pieces, toNote: noteID) }
            return
        }
        guard
            session.acceptsNewContent
                || session.path.last.map({
                    if case .item(let id) = $0 { return session.editingItemID == id }
                    return false
                }) == true
        else {
            explainRefusalIfNeeded()
            return
        }
        // Do Música (⌘C de faixa, link music.apple.com): cartão de música. Sem nada legível, segue o colar comum.
        let music = MusicPasteboardReader.drafts(from: .general)
        if !music.isEmpty {
            importMusic(music, into: currentFolderID, anchor: session.visibleBoardAnchor, animation: importAnimation)
            return
        }
        // De um vCard (⌘C de um contato): cartão de contato. Sem nada legível, segue o colar comum.
        let contacts = ContactVCardReader.drafts(from: .general)
        if !contacts.isEmpty {
            session.importContacts(contacts, into: currentFolderID, at: session.visibleBoardAnchor, animation: importAnimation)
            return
        }
        // De um app da Apple (Copiar Link no Notas, Atalhos, Mapas…): cartão de app. Um link comum segue como link.
        let appLinks = AppLinkPasteboardReader.drafts(from: .general)
        if !appLinks.isEmpty {
            session.importAppLinks(appLinks, into: currentFolderID, at: session.visibleBoardAnchor, animation: importAnimation)
            return
        }
        let content = PasteboardImporter.read()
        let folder = currentFolderID
        if case .text(let text) = content {
            guard session.acceptsNewContent else { return }
            withAnimation(importAnimation) {
                session.importPastedText(text, into: folder, at: session.visibleBoardAnchor)
            }
            isCanvasFocused = true
            return
        }
        let animation = importAnimation
        let anchor = session.visibleBoardAnchor
        Task { await session.importPasted(content, into: folder, anchor: anchor, animation: animation) }
    }

    private func importMusic(
        _ drafts: [MusicDraft], into folderID: UUID?, anchor: BoardPoint?, animation: Animation?
    ) {
        session.importMusic(drafts, into: folderID, at: anchor, animation: animation)
    }

    private func handleEscape() -> KeyPress.Result {
        if detailZoom.imageAnalysis?.escape() == true { return .handled }
        // Busca do painel de leitura em curso: o Esc a desfaz antes de qualquer outra coisa (seleção do mural, volta ao mural),
        // esteja o teclado no campo ou na página.
        if hasReadingPanel, readingTools.isPanelOpen, !readingTools.query.isEmpty {
            readingTools.clearSearch()
            return .handled
        }
        // A forma nas alças é concluída primeiro; concluir já desliga a ferramenta, a não ser que a forma tenha sido solta com
        // Shift (então um segundo Esc a desliga).
        if session.ink.hasPendingShape {
            session.ink.concludePendingShape()
            return .handled
        }
        // A ferramenta de desenho só existe no mural, sem marcação, edição ou pasta aberta: desligá-la vem primeiro e não
        // muda a ordem do resto.
        if session.ink.isActive {
            session.ink.deactivate()
            return .handled
        }
        if session.isMarkingMode || !session.currentSelection.isEmpty || session.selectedConnectorID != nil {
            session.clearSelection()
            return .handled
        }
        if session.editingItemID != nil {
            session.finishEditing()
            return .handled
        }
        if isFolderInfoPresented {
            isFolderInfoPresented = false
            return .handled
        }
        guard !path.isEmpty else { return .ignored }
        goBack()
        return .handled
    }

    private func importFilesResult(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            session.startFileImport(urls)
        case .failure(let error):
            if !error.isFileImporterCancellation { model.lastError = ErrorMessage.message(for: error) }
        }
    }

    @ViewBuilder
    private func destinationLayer(_ destination: Destination, index: Int) -> some View {
        let isTop = index == path.count - 1
        pageBackground(for: destination)
            // O fundo da página cobre também o mural que passa por baixo da lista de murais; o conteúdo começa à direita dela.
            .ignoresSafeArea()
            .heroLink(destination.id, hero)
            .transition(.opacity.combined(with: .leavingWithoutClicks))
            .zIndex(Double(index * 2 + 1))
        // O conteúdo de uma pasta chega um pouco menor e cresce até o lugar (`FolderDepth`); nos outros casos a escala é 1 e fica só
        // a opacidade de sempre. Decidido pela própria página, e não pela pilha: ao voltar, ela sai do mesmo jeito que entrou.
        let hasDepth = FolderDepth.applies(to: destination, level: effectsLevel, reduceMotion: reduceMotion)
        destinationContent(destination)
            .allowsHitTesting(isTop)
            .accessibilityHidden(!isTop)
            .transition(.pageContent(scale: hasDepth ? FolderDepth.contentEntryScale : 1).combined(with: .leavingWithoutClicks))
            .zIndex(Double(index * 2 + 2))
    }

    // MARK: Zoom da página

    /// O que a página aberta no topo da pilha deixa ampliar; nada no mural e nas pastas.
    private var detailZoomTarget: DetailZoomTarget {
        guard case .item(let id)? = path.last, let item = model.item(id: id) else { return .none }
        return DetailZoomTarget(kind: item.kind, isEditing: session.editingItemID == id)
    }

    /// A página aberta no topo da pilha tem painel de leitura (sumário e busca): o PDF, o livro e a nota. O livro só depois de aberto
    /// para leitura (`isBook`): recusado (DRM, layout fixo) ou ainda carregando, ele não tem sumário nem texto para buscar. A nota só
    /// em leitura com texto (`isNote`): em edição o editor tem a busca dele, e nota vazia não tem o que buscar.
    private var zoomPillFitsBesidePanel: Bool {
        ReadingPanel.fitsZoomPillBeside(pillWidth: detailZoom.pillWidth, contentWidth: contentWidth)
    }

    /// O painel começa abaixo da barra da janela e, quando a pílula de zoom não cabe ao lado dele e fica por cima, abaixo dela.
    private var readingPanelTopInset: CGFloat {
        detailZoom.target != .none && !zoomPillFitsBesidePanel ? max(toolbarInset, zoomPillBottom) : toolbarInset
    }

    private var hasReadingPanel: Bool {
        guard case .item(let id)? = path.last, let kind = model.item(id: id)?.kind else { return false }
        return kind == .pdf || (kind == .book && readingTools.isBook) || (kind == .text && readingTools.isNote)
    }

    /// ⌘= ⌘− ⌘0 agem na página aberta quando ela tem o que ampliar; o mural já deixa de publicar o próprio zoom nesse caso.
    private func withDetailZoom(_ content: some View) -> some View {
        content
            .focusedSceneValue(detailZoom.target != .none && session.restorationPhase == .ready ? detailZoom : nil)
            // As ferramentas de leitura (⌃⌘I no menu Visualizar) só existem com um PDF ou um livro aberto.
            .focusedSceneValue(hasReadingPanel && session.restorationPhase == .ready ? readingTools : nil)
            .onChange(of: detailZoomTarget, initial: true) { _, target in detailZoom.target = target }
            // Cada página começa com a foto ajustada.
            .onChange(of: path.last) { _, _ in
                detailZoom.resetImage()
                readingTools.reset()
            }
            .onChange(of: storedTextScale) { _, value in detailZoom.adoptStoredTextScale(value) }
    }

    // MARK: Música

    /// Oferta de assinatura só na janela do mural que pediu; ao fechar, zera o pedido.
    private var musicOfferBinding: Binding<Bool> {
        Binding(
            get: { session.musicPlayback.offer?.boardID == session.boardID },
            set: { if !$0 { session.musicPlayback.offer = nil } })
    }

    private func toggleMusic(_ id: UUID) {
        Task {
            await session.toggleMusic(id)
        }
    }

    // MARK: Lembretes

    private func toggleReminder(_ id: UUID) {
        Task { await session.toggleReminder(id) }
    }

    /// Confere os cartões que apontam para fora do mural (lembretes e referências a arquivo) ao ficar pronto e ao voltar ao app.
    private func withSystemSync(_ content: some View) -> some View {
        withCalendarSync(withReminderSync(content))
            .task(id: session.restorationPhase == .ready) {
                guard session.restorationPhase == .ready else { return }
                session.requestFileReferenceRefresh()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                guard session.restorationPhase == .ready else { return }
                session.requestFileReferenceRefresh()
            }
    }

    /// Confere os cartões de lembrete com o app Lembretes ao ficar pronto, ao mudar e ao voltar ao app.
    private func withReminderSync(_ content: some View) -> some View {
        content
            // O mural fica "pronto" a cada troca de aba, e esta tarefa recomeça junto: relê só se o app Lembretes avisou mudança
            // (o contador é do provedor compartilhado). Voltar ao app, mais abaixo, relê sempre.
            .task(id: session.restorationPhase == .ready) {
                guard session.restorationPhase == .ready, !model.reminderItems.isEmpty else { return }
                await session.refreshRemindersOnReturn()
            }
            // Mudanças no app Lembretes chegam em rajada: espera um instante e confere uma vez só.
            .background {
                SystemChangeTask(changeCount: { session.reminders.changeCount }) {
                    guard session.restorationPhase == .ready else { return }
                    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                    guard !Task.isCancelled, !model.reminderItems.isEmpty, session.hasUncheckedReminderChanges else { return }
                    await session.refreshReminders()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                guard session.restorationPhase == .ready, !model.reminderItems.isEmpty else { return }
                Task { await session.refreshRemindersOnAppActivation() }
            }
    }

    /// Confere os cartões de evento com o Calendário ao ficar pronto, ao mudar e ao voltar ao app.
    private func withCalendarSync(_ content: some View) -> some View {
        content
            // Mesma regra dos lembretes: reaparecer (troca de aba) relê só com aviso novo; voltar ao app relê sempre.
            .task(id: session.restorationPhase == .ready) {
                guard session.restorationPhase == .ready, session.hasCalendarEventCards else { return }
                await session.refreshCalendarEventsOnReturn()
            }
            .background {
                SystemChangeTask(changeCount: { session.calendar.changeCount }) {
                    guard session.restorationPhase == .ready else { return }
                    do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                    guard !Task.isCancelled, session.hasCalendarEventCards, session.hasUncheckedCalendarChanges else { return }
                    await session.refreshCalendarEvents()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                guard session.restorationPhase == .ready, session.hasCalendarEventCards else { return }
                Task { await session.refreshCalendarEventsOnAppActivation() }
            }
    }

    // MARK: Seletor de ⌘

    /// Tempo com o ⌘ segurado até abrir o seletor: segurar sem querer não o abre.
    private static let commandHoldDelay: Duration = .milliseconds(650)

    /// Segurar ⌘ abre o seletor; ⌫ apaga o que está marcado, com confirmação.
    private func withSelection(_ content: some View) -> some View {
        content
            .onModifierKeysChanged(mask: .command, initial: false) { _, keys in
                commandHoldTask?.cancel()
                guard keys.contains(.command) else {
                    session.isCommandSelecting = false
                    return
                }
                // Um atalho (⌘V, ⌘W…) solta o ⌘ antes disso: o seletor não pisca a cada atalho.
                commandHoldTask = Task {
                    do { try await Task.sleep(for: Self.commandHoldDelay) } catch { return }
                    guard !Task.isCancelled else { return }
                    session.isCommandSelecting = true
                }
            }
            // ⌘-Tab: o app perde o foco antes de o ⌘ ser solto, e a janela não vê a soltura.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                commandHoldTask?.cancel()
                session.isCommandSelecting = false
            }
            .onDeleteCommand(perform: selectionDeleteAction)
            .onMoveCommand(perform: selectionMoveAction)
            .onCommand(#selector(NSResponder.selectAll(_:)), perform: selectAllAction)
            .onCommand(#selector(NSText.copy(_:)), perform: copySelectionAction)
            .confirmationDialog(selectionDeleteTitle, isPresented: $isConfirmingSelectionDelete) {
                Button("Apagar", role: .destructive, action: deleteSelection)
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(isConfirmingSelectionDelete ? selectionDeleteWarning : "")
            }
    }

    /// Colar e criar no fundo do mural, só com permissão de edição.
    private var backgroundMenu: BoardBackgroundMenu? {
        guard path.isEmpty, session.acceptsNewContent else { return nil }
        return BoardBackgroundMenu(
            onPaste: handlePaste,
            onNewNote: { createCard(.text) },
            onNewSticky: { createCard(.sticky) },
            onNewTable: { createCard(.table) },
            onNewPlot: { createCard(.plot) },
            onNewFolder: newFolderAction)
    }

    /// Seletor dos cartões soltos, só com o mural na frente.
    private var canvasSelection: CardSelection? {
        path.isEmpty ? CardSelection(session: session) : nil
    }

    /// Barra do centro inferior: a de criação ou, com o seletor aberto, a da seleção.
    @ViewBuilder
    private var bottomBar: some View {
        if session.acceptsNewContent {
            let newFreeTextAction: (() -> Void)? = path.isEmpty ? { beginNewFreeText() } : nil
            Group {
                if session.isSelecting {
                    SelectionBar(
                        count: session.currentSelection.count,
                        onColor: { color in
                            withAnimation(reduceMotion ? nil : .smooth) { session.colorSelection(color) }
                        },
                        session: session,
                        onDelete: { isConfirmingSelectionDelete = true },
                        onCancel: { session.clearSelection() })
                } else {
                    CreationBar(
                        onNewNote: { createCard(.text) },
                        onNewSticky: { createCard(.sticky) },
                        onNewFreeText: newFreeTextAction,
                        onNewFolder: newFolderAction,
                        onAddFiles: { session.beginFileImport(folderID: currentFolderID) },
                        onAddLinks: { openAddLinks() },
                        onAddPhotos: {
                            // Com outra importação em curso o seletor não abre: a sessão já avisou.
                            if session.beginPhotoImport(folderID: currentFolderID) { isPhotoPickerPresented = true }
                        },
                        onAddReminders: { openReminderPicker() },
                        onAddCalendar: { openAppSource(.calendar) },
                        onAddFromApp: { openAppSource($0) })
                }
            }
            .nowPlayingObstacle()
            // A margem lateral faz a barra compacta (só ícones) entrar antes de a completa encostar nas bordas.
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
            .transition(.opacity)
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: session.isSelecting)
        }
    }

    /// ⌫ só age com algo marcado; sem nada, o comando Apagar fica desligado. A ligação marcada vem antes dos cartões e sai sem
    /// confirmação: é uma linha só, e o desfazer a devolve.
    private var selectionDeleteAction: (() -> Void)? {
        // A forma nas alças vem antes de tudo: ainda fora do mural, ela sai sem confirmação e leva junto a entrada no desfazer.
        if session.ink.hasPendingShape {
            return { session.ink.discardPendingShape() }
        }
        if path.isEmpty, session.canEdit, session.selectedConnectorID != nil {
            return { session.deleteSelectedConnector() }
        }
        guard !session.currentSelection.isEmpty else { return nil }
        return { isConfirmingSelectionDelete = true }
    }

    /// As setas movem o grupo marcado: 10 pt, ou 40 pt com ⌥. Sem marcação, ou com pasta ou cartão aberto, fica `nil` e as setas
    /// seguem rolando o mural.
    private var selectionMoveAction: ((MoveCommandDirection) -> Void)? {
        guard path.isEmpty, session.canEdit, !session.currentSelection.isEmpty else { return nil }
        return { direction in
            let step = NSEvent.modifierFlags.contains(.option) ? NudgeDirection.accessibilityStep : NudgeDirection.keyStep
            session.nudgeSelection(by: NudgeDirection(direction).offset(step: step))
        }
    }

    /// ⌘A marca todos os cartões, só com o mural na frente; num campo de texto, o Selecionar Tudo do próprio campo vem antes.
    private var selectAllAction: (() -> Void)? {
        guard path.isEmpty, session.restorationPhase == .ready else { return nil }
        return { session.selectAll() }
    }

    /// ⌘C copia o cartão marcado, como o "Copiar" do menu dele. Vale com um só marcado: copiar vários não tem formato único.
    private var copySelectionAction: (() -> Void)? {
        guard detailZoom.imageAnalysis?.isActive != true, session.currentSelection.count == 1,
            let id = session.currentSelection.first, let item = model.item(id: id)
        else {
            return nil
        }
        return { PasteboardExporter.copy(item, from: model) }
    }

    private var selectionDeleteTitle: String {
        let count = session.currentSelection.count
        return String(localized: "Apagar \(count) cartões?", comment: "Confirmação de exclusão; valor: quantidade de cartões marcados")
    }

    private var selectionDeleteWarning: String {
        let items = session.currentSelection.compactMap { model.item(id: $0) }
        return ItemKind.deleteWarning(forSelection: items) { model.descendantCount(of: $0) }
    }

    private func deleteSelection() {
        withAnimation(reduceMotion ? nil : .smooth) {
            session.deleteSelection()
        }
        isCanvasFocused = true
    }

    /// Folhas de nome (renomear o mural e nova pasta) e avisos da sessão.
    private func withDialogs(_ content: some View) -> some View {
        content
            .sheet(isPresented: $isRenamePresented) {
                NameSheet(
                    title: String(localized: "Renomear mural", comment: "Título da folha para mudar o nome de um quadro da biblioteca"),
                    text: $boardNameDraft, actionTitle: "Renomear", validate: BoardName.issue(in:),
                    onCancel: { isRenamePresented = false }, onConfirm: { renameBoard(to: boardNameDraft) })
            }
            .sheet(isPresented: $isNewFolderPresented) {
                NameSheet(
                    title: String(localized: "Nova Pasta de Cartões"), placeholder: "Nome da pasta", text: $folderNameDraft,
                    actionTitle: "Criar",
                    onCancel: { isNewFolderPresented = false }, onConfirm: { createFolder(named: folderNameDraft) })
            }
            .sheet(item: $renamingCard) { request in
                let kind = model.item(id: request.id)?.kind
                let isMedia = kind == .image || kind == .video
                NameSheet(
                    title: isMedia
                        ? (kind == .image ? String(localized: "Título da foto") : String(localized: "Título do vídeo"))
                        : String(localized: "Renomear cartão"),
                    placeholder: isMedia ? "Título" : "Nome do cartão", text: $cardNameDraft,
                    actionTitle: isMedia ? "Salvar" : "Renomear",
                    hint: isMedia ? "O título aparece no cartão. Deixe em branco para tirar o título." : nil,
                    onCancel: { renamingCard = nil }, onConfirm: { renameCard(request.id) })
            }
            .sheet(item: $captioningCard) { request in
                captionSheet(for: request.id)
            }
            .sheet(item: $taggingCard) { request in
                tagsSheet(for: request.id)
            }
            .sheet(item: $reminderRequest) { request in
                ReminderPickerSheet(session: session, request: request)
            }
            .sheet(item: $addLinksRequest) { request in
                AddLinksSheet(request: request) { drafts in
                    session.addLinks(drafts, into: request.folderID, at: request.anchor, animation: importAnimation)
                }
            }
            .sheet(
                item: $appSourceRequest,
                onDismiss: {
                    guard let request = pendingAudioImport else { return }
                    pendingAudioImport = nil
                    session.beginFileImport(folderID: request.folderID, types: [.audio], anchor: request.anchor)
                }
            ) { request in
                AppSourceSheet(request: request, session: session, onChooseAudioFile: { pendingAudioImport = request })
            }
            .sheet(
                isPresented: $session.isMarkdownExportPresented,
                onDismiss: {
                    guard !pendingMarkdown.isEmpty else { return }
                    let files = pendingMarkdown
                    pendingMarkdown = []
                    session.saveMarkdown { files }
                }
            ) {
                MarkdownExportSheet(session: session, model: model) { pendingMarkdown = $0 }
            }
            .sheet(isPresented: $session.isSaveCopyOptionsPresented) {
                SaveCopyOptionsSheet(
                    onCancel: { session.isSaveCopyOptionsPresented = false },
                    onContinue: { includeLocation in
                        session.isSaveCopyOptionsPresented = false
                        session.beginSaveCopy(includeLocation: includeLocation)
                    })
            }
            // Só os botões da folha a fecham, e eles tiram o pedido da fila: gravar `nil` aqui levaria o próximo junto.
            .sheet(item: Binding(get: { session.workbookChoices.first }, set: { _ in })) { choice in
                WorkbookChoiceSheet(
                    workbook: choice.workbook,
                    onCancel: { session.finishChoice(choice, adding: nil, animation: nil) },
                    onAdd: { session.finishChoice(choice, adding: ($0, $1), animation: importAnimation) })
            }
            .sheet(item: $session.chartEditing) { request in
                ChartEditorSheet(
                    cardTitle: request.title, table: request.table, chart: request.chart,
                    onCancel: { session.chartEditing = nil },
                    onSave: { chart in
                        session.chartEditing = nil
                        session.setChart(chart, isShown: true, for: request.id)
                    })
            }
            .sheet(item: $session.figureExport) { item in
                FigureExportSheet(
                    item: item, onCancel: { session.figureExport = nil },
                    onCopy: { options in
                        session.figureExport = nil
                        Task { await session.copyFigure(of: item, options: options) }
                    },
                    onExport: { options in
                        session.figureExport = nil
                        session.exportFigure(of: item, options: options)
                    })
            }
            .sheet(item: $freeTextEditor) { request in
                if let freeText = model.freeText(id: request.id) {
                    BoardFreeTextEditorView(
                        initialText: freeText.text,
                        onSave: { text in
                            if request.isNew && BoardFreeText.normalized(text).isEmpty {
                                session.deleteFreeText(request.id)
                            } else {
                                session.updateFreeText(request.id, text: text)
                            }
                            freeTextEditor = nil
                            isCanvasFocused = true
                        },
                        onCancel: {
                            if request.isNew { session.deleteFreeText(request.id) }
                            freeTextEditor = nil
                            isCanvasFocused = true
                        }
                    )
                } else {
                    // Se o texto livre sumir durante a edição (ex.: apagado por outro Mac via iCloud), fecha a folha automaticamente
                    // em vez de deixar a pessoa presa diante de uma folha vazia.
                    VStack(spacing: 12) {
                        Button("Fechar") {
                            freeTextEditor = nil
                            isCanvasFocused = true
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                    .padding()
                    .task {
                        freeTextEditor = nil
                        isCanvasFocused = true
                    }
                }
            }
            .alert(
                session.notice?.title ?? "",
                isPresented: Binding(
                    get: { session.notice != nil },
                    set: { if !$0 { session.notice = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(session.notice?.message ?? "")
            }
    }

    @ViewBuilder
    private func captionSheet(for itemID: UUID) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(
                model.item(id: itemID)?.caption == nil
                    ? String(localized: "Adicionar legenda") : String(localized: "Editar legenda")
            )
            .font(.headline)
            TextField("Legenda", text: $cardCaptionDraft, axis: .vertical)
                .textFieldStyle(.bordered)
                .textInputBorderShape(.roundedRectangle)
                .lineLimit(2...4)
            Text("Deixe o campo vazio para remover a legenda.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) {
                    captioningCard = nil
                    isCanvasFocused = true
                }
                .keyboardShortcut(.cancelAction)
                Button("Salvar") { saveCaption(for: itemID) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 400)
    }

    @ViewBuilder
    private func tagsSheet(for itemID: UUID) -> some View {
        TagEditorSheet(
            title: model.item(id: itemID).map(CardAccessibilityValue.name(for:)) ?? "",
            tags: $cardTagsDraft,
            catalog: tabs?.search?.tags ?? [],
            colorFor: { tabs?.organization?.organization.tagColor(for: $0) },
            onSetColor: { name, color in Task { await tabs?.organization?.setTagColor(color, for: name) } },
            onCancel: {
                taggingCard = nil
                isCanvasFocused = true
            },
            onSave: { saveTags(for: itemID) })
    }

    private func handle(_ request: FocusedBoardActionRequest) {
        switch request {
        case .rename:
            boardNameDraft = session.title
            isRenamePresented = true
        case .promoteDraft:
            // O rascunho vira mural salvo na mesma aba.
            Task {
                guard let route = await session.promoteDraft(named: session.title),
                    let tabs, let tabID = tabs.tabID(of: session)
                else { return }
                tabs.replace(tabID, with: route)
            }
        case .newFolder:
            beginNewFolder()
        case .tileBoard:
            tileBoard()
        case .addReminders:
            if session.acceptsNewContent { openReminderPicker() }
        case .addLinks:
            if session.acceptsNewContent { openAddLinks() }
        case .addFromApp(let app):
            if session.acceptsNewContent { openAppSource(app) }
        }
    }

    private func openReminderPicker() {
        reminderRequest = ReminderPickerRequest(folderID: currentFolderID)
    }

    private func openAddLinks() {
        addLinksRequest = AddLinksRequest(folderID: currentFolderID, anchor: session.visibleBoardAnchor)
    }

    private func openAppSource(_ app: AppleApp) {
        // Contatos não tem folha: vai direto ao painel de arquivos de vCard.
        if app == .contacts {
            session.beginContactImport(folderID: currentFolderID, anchor: session.visibleBoardAnchor)
            return
        }
        appSourceRequest = AppSourceRequest(app: app, folderID: currentFolderID, anchor: session.visibleBoardAnchor)
    }

    private func renameBoard(to value: String) {
        isRenamePresented = false
        Task {
            await session.rename(to: value)
            tabs?.libraryDidChange()
        }
    }

    // MARK: Níveis

    @ViewBuilder
    private func pageBackground(for destination: Destination) -> some View {
        switch destination {
        case .collection(let id):
            // A pasta com cor tinge de leve a própria página; os itens de dentro continuam como estão.
            SurfaceFill(.collectionPage)
                .overlay {
                    if let tag = model.item(id: id)?.colorTag {
                        tag.color.opacity(0.06)
                    }
                }
        case .item: SurfaceFill(.itemPage)
        }
    }

    @ViewBuilder
    private func destinationContent(_ destination: Destination) -> some View {
        switch destination {
        case .collection(let id):
            if let folder = model.item(id: id) {
                CollectionView(
                    folder: folder, model: model, session: session, hero: hero, filter: filter,
                    colorFilter: session.colorFilter, onRename: beginRenameCard,
                    onEditCaption: beginEditingCaption, onEditTags: beginEditingTags
                ) {
                    childID in
                    // Pasta abre outro nível de pasta; o resto abre a página do item.
                    let isFolder = model.item(id: childID)?.kind == .folder
                    open([isFolder ? .collection(childID) : .item(childID)])
                }
            }
        case .item(let id):
            if let item = model.item(id: id) {
                // A página mede a própria área: a coluna de leitura de cada tipo acompanha a largura da janela.
                let page = ReadingLayoutReader {
                    ItemDetailView(item: item, model: model, session: session, onClose: goBack, onEditTags: beginEditingTags)
                }
                if item.kind == .pdf || item.kind == .book || item.kind == .text {
                    // O PDF, o livro e a nota ganham o painel de leitura à direita; a página recua na largura dele.
                    ReadingPanelHost(tools: readingTools, topInset: readingPanelTopInset) { page }
                        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: readingTools.isPanelOpen)
                } else {
                    page
                }
            }
        }
    }

    // MARK: Navegação

    /// Cada nível começa sem filtro: um destaque escolhido no mural não deve
    /// esmaecer o conteúdo da pasta. O foco fica no mural para ⌘V e Esc continuarem.
    private func open(_ destinations: [Destination]) {
        // Um nível já aberto não entra de novo: repetiria ids na pilha e na transição.
        let newLevels = destinations.filter { !path.contains($0) }
        guard !newLevels.isEmpty else { return }
        withAnimation(navigationAnimation) {
            session.setNavigation(path: session.path + newLevels, filter: nil)
        }
        isFolderInfoPresented = false
        isCanvasFocused = true
    }

    /// Entrega à sessão o desfazer da janela e o jeito de trazer a aba dela para a frente: a entrada de desfazer de uma aba que
    /// está no fundo age no mural dela, então a aba aparece antes, para a pessoa ver o que mudou.
    private func connectUndo(_ manager: UndoManager?) {
        session.undoManager = manager
        session.undoAnimation = reduceMotion ? nil : .smooth
        session.revealForUndo = { [weak session, weak tabs] in
            guard let session, let tabs, let tabID = tabs.tabID(of: session), tabs.selected?.id != tabID else { return }
            tabs.select(tabID)
        }
    }

    /// Organizar Mural: mosaico no formato da janela, com desfazer, e depois "Ajustar à janela".
    private func tileBoard() {
        // A área de agora, mesmo com `viewport` parado durante a animação da barra lateral.
        let viewport = session.zoom.metrics.containerSize
        let aspect = viewport.height > 0 ? viewport.width / viewport.height : BoardTiling.defaultAspect
        let animation: Animation? = reduceMotion ? nil : .smooth(duration: 0.5)
        var arrangement: BoardArrangement?
        withAnimation(animation) {
            arrangement = session.tileBoard(aspect: aspect)
        }
        guard let arrangement else { return }
        if let undoManager {
            session.registerUndo(of: arrangement, in: undoManager, animation: animation)
        }
        // O mural ainda não mediu a extensão nova: atualiza antes de ajustar o zoom.
        let extent = model.rootExtent
        session.zoom.contentExtent = CGSize(width: extent.width, height: extent.height)
        session.zoom.contentGeometry = CanvasZoom.geometry(of: model)
        session.zoom.fitToWindow()
    }

    /// Botão Pasta da barra: só no mural, com nada aberto por cima.
    private var newFolderAction: (() -> Void)? {
        guard session.acceptsNewFolder else { return nil }
        return { beginNewFolder() }
    }

    /// Pede o nome da pasta nova; o pedido do menu chega aqui também.
    private func beginNewFolder() {
        guard session.acceptsNewFolder else { return }
        folderNameDraft = ""
        isNewFolderPresented = true
    }

    /// Cria a pasta no mural e a abre, vazia, crescendo a partir do cartão novo.
    private func createFolder(named name: String) {
        isNewFolderPresented = false
        withAnimation(navigationAnimation) {
            _ = session.createFolder(named: name)
        }
        isFolderInfoPresented = false
        isCanvasFocused = true
    }

    private func beginNewFreeText() {
        guard path.isEmpty, let id = session.createFreeText() else { return }
        freeTextEditor = BoardFreeTextEditorRequest(id: id, isNew: true)
    }

    private func beginEditingFreeText(_ id: UUID) {
        guard path.isEmpty, model.freeText(id: id) != nil else { return }
        freeTextEditor = BoardFreeTextEditorRequest(id: id, isNew: false)
    }

    /// Pede o nome novo de qualquer cartão, começando pelo atual.
    private func beginRenameCard(_ itemID: UUID) {
        let item = model.item(id: itemID)
        // Foto e vídeo sem título da pessoa começam com o campo vazio: o nome do arquivo não é um título.
        let isMedia = item?.kind == .image || item?.kind == .video
        // O lugar do Mapas sem nome da pessoa também: o título guardado pode ter vindo do MapKit.
        let hidesTitle = (isMedia && item?.titleSetByUser != true) || item?.hasUnauthoredMapTitle == true
        cardNameDraft = hidesTitle ? "" : item?.title ?? ""
        renamingCard = CardRenameRequest(id: itemID)
    }

    private func renameCard(_ itemID: UUID) {
        renamingCard = nil
        session.renameItem(itemID, to: cardNameDraft)
        isCanvasFocused = true
    }

    private func beginEditingCaption(_ itemID: UUID) {
        cardCaptionDraft = model.item(id: itemID)?.caption ?? ""
        captioningCard = CardCaptionRequest(id: itemID)
    }

    private func saveCaption(for itemID: UUID) {
        session.setCaption(cardCaptionDraft, for: itemID)
        captioningCard = nil
        isCanvasFocused = true
    }

    private func beginEditingTags(_ itemID: UUID) {
        cardTagsDraft = model.item(id: itemID)?.tags ?? []
        taggingCard = CardTagsRequest(id: itemID)
    }

    private func saveTags(for itemID: UUID) {
        session.setTags(cardTagsDraft, for: itemID)
        taggingCard = nil
        isCanvasFocused = true
    }

    /// Cria o cartão e abre a página dele já editando, crescendo a partir do cartão.
    private func createCard(_ kind: ItemKind) {
        withAnimation(navigationAnimation) {
            _ = session.createCard(kind)
        }
        isFolderInfoPresented = false
    }

    private func goBack() {
        guard !path.isEmpty else { return }
        withAnimation(navigationAnimation) {
            session.setNavigation(path: Array(session.path.dropLast()), filter: nil)
        }
        isFolderInfoPresented = false
        isCanvasFocused = true
    }
}

extension RootView {
    /// O que a dica do mural vazio diz abaixo de "Mural vazio": como pôr conteúdo, só quando dá para pôr; num mural que só se vê
    /// ou que ainda baixa do iCloud não há barra embaixo e colar é recusado, então a dica diz o motivo.
    static func emptyBoardMessage(acceptsNewContent: Bool, isAwaitingCloud: Bool, isReadOnly: Bool) -> String? {
        if acceptsNewContent { return String(localized: "Cole com ⌘V, arraste arquivos para a janela ou use a barra embaixo.") }
        if isAwaitingCloud { return String(localized: "Baixando do iCloud…") }
        return isReadOnly ? String(localized: "Somente leitura") : nil
    }
}

/// Espera os avisos de mudança de um app do sistema (Lembretes, Calendário) numa folha sem conteúdo: o contador é lido só aqui
/// (pelo `changeCount` chamado no corpo desta folha), e cada aviso refaz esta folha, não a raiz do mural com o mural inteiro.
private struct SystemChangeTask: View {
    let changeCount: () -> Int
    let action: () async -> Void

    var body: some View {
        Color.clear.task(id: changeCount()) { await action() }
    }
}

#if DEBUG
extension RootView {
    /// Os testes provam com esta contagem que um aviso do Lembretes ou do Calendário não refaz a raiz do mural aberto.
    private(set) static var loadedEvaluations = 0

    static func noteLoadedEvaluation() { loadedEvaluations += 1 }
}
#endif

/// Folha que antecede o painel de salvar uma cópia: explica o que a cópia leva e deixa a pessoa decidir sobre a localização.
/// O interruptor começa desligado a cada abertura, porque a folha é criada de novo cada vez que aparece.
private struct SaveCopyOptionsSheet: View {
    let onCancel: () -> Void
    let onContinue: (_ includeLocation: Bool) -> Void
    @State private var includeLocation = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Salvar uma Cópia").font(.headline)
            Text(
                "A cópia leva os cartões, as imagens, os vídeos e as prévias dos links. Ficam de fora a origem dos downloads, as etiquetas do Finder, os vínculos com o Lembretes e com a biblioteca do Música, os números de série das câmeras e a posição de leitura. Documentos PDF vão como estão."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Toggle("Incluir a localização das fotos e vídeos", isOn: $includeLocation)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Continuar…") { onContinue(includeLocation) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

/// Isola o modificador de exportação da grande cadeia de overlays da janela,
/// evitando que o type-checker misture todos os destinos de navegação.
private struct SaveCopyExporter: View {
    @Bindable var session: BoardWindowSession

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .fileExporter(
                isPresented: $session.isExporterPresented,
                document: session.exportDocument,
                contentType: .muralPackage,
                // Um mural salvo antes da regra do nome pode ter `:` ou `/`, que o painel de salvar não aceita.
                defaultFilename: BoardName.sanitized(session.title)
            ) { result in
                finish(result)
            } onCancellation: {
                finish(nil)
            }
    }

    private func finish(_ result: Result<URL, any Error>?) {
        guard let operationID = session.exportTransfer?.operationID else { return }
        Task { await session.finishSaveCopy(result, operationID: operationID) }
    }
}

/// A faixa do topo numa view própria: o andamento muda a cada foto, e lido na raiz refaria a janela inteira a cada mudança.
/// Mostra o andamento de uma importação (com Cancelar) ou de uma exportação, ou o mural que espera o iCloud ou só pode ser
/// visto. É a mesma regra de `canEdit`/`isAwaitingCloud`.
struct EditStatusBanner: View {
    let session: BoardWindowSession
    let model: BoardModel

    var body: some View {
        if let progress = session.importProgress {
            HStack(spacing: 10) {
                ProgressView {
                    Text(progress).font(.callout)
                }
                .controlSize(.small)
                Button("Cancelar", action: session.cancelImport)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(session.isCancellingImport)
                    .accessibilityIdentifier("import-cancel")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            // Por fora do vidro: o grupo leva o andamento no rótulo e mantém o Cancelar como filho.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(progress)
            .accessibilityIdentifier("import-progress")
        }
        // A faixa de importação aparece também junto de "Baixando do iCloud…" e de "Somente leitura", além da de exportação:
        // as duas empilham pelo `VStack` do topo.
        if let progress = session.exportProgress {
            ProgressView {
                Text(progress).font(.callout)
            }
            .controlSize(.small)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("export-progress")
        } else if let warning = session.exportWarning {
            Label(warning, systemImage: "exclamationmark.circle")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .rect(cornerRadius: 20))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("export-warning")
        } else if session.restorationPhase == .ready, session.isAwaitingCloud {
            ProgressView {
                Text("Baixando do iCloud…").font(.callout)
            }
            .controlSize(.small)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .combine)
        } else if session.restorationPhase == .ready, model.isReadOnly {
            Label("Somente leitura", systemImage: "eye")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .glassEffect(.regular, in: .rect(cornerRadius: 20))
                .accessibilityElement(children: .combine)
        }
    }
}

/// A página que está saindo fica na tela durante a volta, acima do mural: sem isto ela recebia o clique dado no cartão.
private struct PageHitTesting: ViewModifier {
    let isEnabled: Bool
    func body(content: Content) -> some View { content.allowsHitTesting(isEnabled).accessibilityHidden(!isEnabled) }
}

extension AnyTransition {
    fileprivate static let leavingWithoutClicks = AnyTransition.asymmetric(
        insertion: .identity,
        removal: .modifier(active: PageHitTesting(isEnabled: false), identity: PageHitTesting(isEnabled: true)))
}
