import AppKit
import MuralEditorKit
import MuralKit
import Observation
import SwiftUI

/// A barra da janela, montada em AppKit como a do Safari.
///
/// No SwiftUI cada item da barra fica com a largura ideal dele e o espaço que sobra não vai para item nenhum: a faixa de
/// abas não tinha como esticar e a largura dela era adivinhada com números fixos, que erravam conforme a barra lateral e
/// o tamanho da janela. Aqui a faixa é um item elástico: restrições de Auto Layout dizem a largura mínima e a máxima dela,
/// e o próprio sistema reparte o espaço entre os itens em qualquer tamanho de janela e versão do macOS. A barra é uma faixa
/// só sobre a janela inteira, como a do Xcode: a lista de murais começa embaixo dela, e os botões são os mesmos com a barra
/// lateral aberta ou fechada.
///
/// Os botões são `NSButton` no estilo de barra (o sistema desenha, centraliza o símbolo e põe o vidro), com os mesmos
/// identificadores de acessibilidade de antes; o zoom, o compartilhar/exportar e o compartilhar do iCloud continuam sendo as
/// views SwiftUI de sempre, hospedadas. Itens vizinhos dividem a mesma cápsula de vidro; o espaço do sistema (`.space`)
/// separa os grupos. Os identificadores dos itens são contrato: a personalização da pessoa é gravada por eles.
@MainActor
final class WindowToolbar: NSObject, NSToolbarDelegate, NSMenuItemValidation, NSPopoverDelegate {
    let toolbar: NSToolbar
    private let tabs: MuralTabs
    private let undoState: UndoState
    private let remoteContent: RemoteContentConsent?
    private var popover: NSPopover?
    /// A janela do mural (em tela cheia a barra mora em outra janela: a borda da lista é medida pela do mural).
    private weak var mainWindow: NSWindow?
    private weak var edgeView: SidebarEdgeView?
    private weak var edgeItem: NSToolbarItem?
    private weak var sidebarButton: NSButton?
    /// Onde o espaçador começa, contado da borda esquerda da janela da barra. É medido com ele à mostra e usado quando ele
    /// está escondido: aí a view sai da janela e não dá para medi-la.
    private var spacerOffset: CGFloat?
    /// O último progresso da lista, guardado para quando o item for criado depois dele.
    private var sidebarProgress: Double = 0
    /// Distância entre o fim do espaçador e o começo do botão: medida com o espaçador à mostra e mantida enquanto ele está
    /// escondido.
    private var measuredGap = SidebarEdgeMetrics.defaultGap
    /// Ouve a mudança das preferências para mostrar ou esconder o botão de ajuda assim que a pessoa mexe nos Ajustes.
    private var visibilityObservation: ObservationTracking.Token?
    private var defaultsObserver: (any NSObjectProtocol)?

    init(tabs: MuralTabs, undoState: UndoState, remoteContent: RemoteContentConsent? = nil) {
        self.tabs = tabs
        self.undoState = undoState
        self.remoteContent = remoteContent
        toolbar = NSToolbar(identifier: Self.toolbarIdentifier)
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsDisplayModeCustomization = false
        toolbar.allowsUserCustomization = true
        toolbar.autosavesConfiguration = true
        tabs.windowToolbar = self
    }

    isolated deinit {
        if let defaultsObserver { NotificationCenter.default.removeObserver(defaultsObserver) }
        popover?.delegate = nil
        popover?.close()
        toolbar.delegate = nil
    }

    /// Põe a barra na janela. O título fica escondido: o nome do mural já está na aba.
    func install(in window: NSWindow) {
        mainWindow = window
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        // Uma vez só: quem depois devolver o botão ao fim, na mesma ordem antiga, mantém a escolha.
        let defaults = AppearancePreferences.appDefaults
        if !defaults.bool(forKey: Self.newBoardMigrationKey) {
            defaults.set(true, forKey: Self.newBoardMigrationKey)
            let identifiers = toolbar.items.map(\.itemIdentifier)
            if let index = Self.newBoardIndexForPreviousDefault(identifiers) {
                toolbar.removeItem(at: identifiers.count - 1)
                toolbar.insertItem(withItemIdentifier: .newBoard, at: index)
            }
        }
        updateHomeAndGalleryItems()
        watchGalleryVisibility()
        if defaultsObserver == nil {
            defaultsObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateHomeAndGalleryItems() }
            }
        }
    }

    /// Item escondido não é revalidado pelo sistema (nem por `validateVisibleItems`): quem o escondeu tem de mostrá-lo. Por
    /// isso a casa, os botões de grade e lista, o de ajuda e o Compartilhar são trocados aqui, direto, e não só no `validate()`
    /// de cada um.
    private func updateHomeAndGalleryItems() {
        toolbar.items.forEach(applyHomeOrGalleryVisibility)
    }

    private func applyHomeOrGalleryVisibility(to item: NSToolbarItem) {
        let showsHome = tabs.hasVisibleBoard
        switch item.itemIdentifier {
        case .home: if item.isHidden == showsHome { item.isHidden = !showsHome }
        case .galleryGrid, .galleryList: if item.isHidden != showsHome { item.isHidden = showsHome }
        case .help:
            // Escondido, o `validate()` do botão não roda mais: sem isto, religar o ajuste só o traria de volta ao reabrir o app.
            let hidden = !TutorialPreference.showsButton()
            if item.isHidden != hidden { item.isHidden = hidden }
        case .magneticGrid:
            item.validate()
        #if DEBUG
        case .iCloudShare:
            // Escondido por falta de mural salvo, o `validate()` do item não roda mais: sem isto, abrir um mural salvo na aba
            // não o traria de volta.
            let hidden = tabs.shareTarget == nil
            if item.isHidden != hidden { item.isHidden = hidden }
        #endif
        default: break
        }
    }

    /// Item posto na barra depois da instalação (personalizar, arrastar da paleta): nasce com a regra da casa já aplicada,
    /// porque o `validate()` não roda para item escondido. A paleta usa cópias e não passa por aqui.
    func toolbarWillAddItem(_ notification: Notification) {
        guard let item = notification.userInfo?["item"] as? NSToolbarItem else { return }
        applyHomeOrGalleryVisibility(to: item)
    }

    /// A casa e os botões de grade e lista trocam de lugar quando a galeria abre ou fecha, ou a aba muda, e o Compartilhar
    /// aparece ou some conforme a aba ativa tenha um mural salvo: o sistema só revalida a barra por eventos da janela, e a
    /// troca não pode esperar o próximo.
    private func watchGalleryVisibility() {
        visibilityObservation = withContinuousObservation(options: .didSet) { [weak self] event in
            guard let self else { return }
            _ = tabs.hasVisibleBoard
            #if DEBUG
            _ = tabs.shareTarget != nil
            #endif
            if event.kind == .didSet {
                Task { @MainActor [weak self] in
                    self?.updateHomeAndGalleryItems()
                    self?.toolbar.validateVisibleItems()
                }
            }
        }
    }

    /// Fecha o popover aberto (tema ou informações): ele é do mural da aba, e trocar de aba o encerra.
    func closePopover() {
        let current = popover
        popover = nil
        current?.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        guard popover === notification.object as? NSPopover else { return }
        popover = nil
    }

    // MARK: Conjunto

    /// Identificador novo para aplicar o conjunto padrão revisado (Voltar/Avançar ao estilo Safari, Desfazer separado e seletor de murais).
    static let toolbarIdentifier = "mural.window.7"
    /// Marca que a mudança do Novo Mural para junto das abas já foi conferida nesta conta.
    static let newBoardMigrationKey = "mural.window.7.newBoardBesideTabs"
    static let shareLabelSide: CGFloat = 36

    /// O conjunto padrão, em sete grupos: lista | navegação (Voltar/Avançar) | visão e mural | abas e + | desfazer e refazer |
    /// informação e compartilhar | galeria, painel e seletor de murais.
    static let defaultIdentifiers: [NSToolbarItem.Identifier] = [
        .sidebarEdge, .sidebar, .space, .space, .navigateBack, .navigateForward, .space,
        .zoom, .minimap, .theme, .favorite, .space,
        .tabs, .newBoard, .space,
        .undo, .redo, .space,
        .info, .export, .help, .iCloudShare, .space,
        .home, .galleryGrid, .galleryList, .panel, .boardPicker,
    ]

    /// O índice de destino se a barra ainda usar a ordem exata do padrão anterior.
    static func newBoardIndexForPreviousDefault(_ identifiers: [NSToolbarItem.Identifier]) -> Int? {
        let previous = defaultIdentifiers.filter { $0 != .newBoard } + [.newBoard]
        guard identifiers == previous || identifiers == previous.filter({ $0 != .iCloudShare }) else { return nil }
        return identifiers.firstIndex(of: .tabs).map { $0 + 1 }
    }

    /// Os que ficam na paleta de personalização, fora do padrão.
    static let optionalIdentifiers: [NSToolbarItem.Identifier] = [
        .fit, .newNote, .newSticky, .newBoardFolder, .textEditor, .appearance, .magneticGrid,
    ]

    /// O comando da barra de menus que faz o mesmo que cada botão da barra (padrão e paleta); a borda da lista não é botão. Todo
    /// item novo da barra entra aqui: a ação precisa ter caminho pelo teclado e pelo menu (HIG › Toolbars), e o teste de
    /// `SidebarEdgeMetricsTests` falha se algum identificador ficar sem comando. Não aparece na interface, então não entra no catálogo.
    static let menuEquivalents: [NSToolbarItem.Identifier: String] = [
        .sidebar: "Visualizar › Mostrar Barra Lateral",
        .navigateBack: "Visualizar › Voltar",
        .navigateForward: "Visualizar › Avançar",
        .undo: "Editar › Desfazer",
        .redo: "Editar › Refazer",
        .zoom: "Visualizar › Aproximar, Afastar, Tamanho Real",
        .theme: "Visualizar › Tema do Mural…",
        .textEditor: "Janela › Abrir Editor de Texto",
        .favorite: "Arquivo › Adicionar aos Favoritos",
        .tabs: "Janela › Mostrar Aba Seguinte, Mostrar Aba Anterior",
        .info: "Arquivo › Informações do Mural…",
        .export: "Arquivo › Exportar como Imagem…, Salvar uma Cópia…",
        .help: "Ajuda › Ajuda do Buvard",
        .iCloudShare: "Arquivo › Compartilhar…",
        .home: "Visualizar › Galeria em Grade, Galeria em Lista",
        .galleryGrid: "Visualizar › Galeria em Grade",
        .galleryList: "Visualizar › Galeria em Lista",
        .panel: "Janela › Abrir Painel de Murais",
        .boardPicker: "Arquivo › Escolher Mural…",
        .newBoardFolder: "Arquivo › Nova Pasta de Murais…",
        .newBoard: "Arquivo › Novo Mural…",
        .fit: "Visualizar › Ajustar à Janela",
        .minimap: "Visualizar › Mostrar Minimapa",
        .magneticGrid: "Visualizar › Grade magnética",
        .newNote: "Arquivo › Nova Nota",
        .newSticky: "Arquivo › Nova Nota Adesiva",
        .appearance: "Visualizar › Aparência",
    ]

    /// A borda e o botão da lista ficam sempre nas duas primeiras posições: personalizar não os move.
    static let immovableIdentifiers: Set<NSToolbarItem.Identifier> = [.sidebarEdge, .sidebar]

    /// Nada além deles entra antes do índice 2.
    static func canInsert(_ identifier: NSToolbarItem.Identifier, at index: Int) -> Bool {
        immovableIdentifiers.contains(identifier) || index >= immovableIdentifiers.count
    }

    func toolbarImmovableItemIdentifiers(_ toolbar: NSToolbar) -> Set<NSToolbarItem.Identifier> {
        Self.immovableIdentifiers
    }

    func toolbar(_ toolbar: NSToolbar, itemIdentifier: NSToolbarItem.Identifier, canBeInsertedAt index: Int) -> Bool {
        Self.canInsert(itemIdentifier, at: index)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        #if DEBUG
        if tabs.cloudSync()?.isEnabled == true { return Self.defaultIdentifiers }
        #endif
        return Self.defaultIdentifiers.filter { $0 != .iCloudShare }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        var allowed: [NSToolbarItem.Identifier] = []
        for identifier in toolbarDefaultItemIdentifiers(toolbar) + Self.optionalIdentifiers where !allowed.contains(identifier) {
            allowed.append(identifier)
        }
        return allowed + [.flexibleSpace]
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
        case .sidebarEdge: sidebarEdgeItem(insertsIntoToolbar: flag)
        case .sidebar: sidebarItem(insertsIntoToolbar: flag)
        case .navigateBack: navigationItem(forward: false)
        case .navigateForward: navigationItem(forward: true)
        case .tabs: tabStripItem()
        case .zoom:
            hostedMenuItem(
                .zoom,
                title: String(localized: "Zoom", comment: "Nome do botão de zoom da barra da janela"),
                help: String(localized: "Zoom do mural", comment: "Dica do botão de zoom da barra da janela"),
                menu: zoomMenu(), content: ZoomToolbarMenu(tabs: tabs))
        case .undo: undoItem(redo: false)
        case .redo: undoItem(redo: true)
        case .theme: themeItem()
        case .favorite: favoriteItem()
        case .info: infoItem()
        case .export:
            hostedMenuItem(
                .export,
                title: String(localized: "Compartilhar ou Exportar", comment: "Nome do botão de compartilhar ou exportar da barra"),
                help: String(localized: "Compartilhar ou exportar o mural", comment: "Dica do botão de compartilhar ou exportar"),
                menu: exportMenu(),
                content: ShareExportToolbarMenu(tabs: tabs))
        case .help: helpItem()
        #if DEBUG
        case .iCloudShare: iCloudShareItem()
        #endif
        case .home: homeItem()
        case .galleryGrid: galleryItem(.grid)
        case .galleryList: galleryItem(.list)
        case .boardPicker: boardPickerItem()
        case .newBoardFolder: newBoardFolderItem()
        case .newBoard: newBoardItem()
        case .panel: panelItem()
        case .fit: fitItem()
        case .minimap: minimapItem()
        case .magneticGrid: magneticGridItem()
        case .newNote: newCardItem(note: true)
        case .newSticky: newCardItem(note: false)
        case .textEditor: textEditorItem()
        case .appearance: appearanceItem()
        default: nil
        }
    }

    // MARK: Itens

    private func sidebarItem(insertsIntoToolbar: Bool) -> NSToolbarItem {
        let item = buttonItem(
            .sidebar, title: String(localized: "Murais", comment: "Nome do botão da barra lateral de murais"),
            symbol: "sidebar.left", accessibilityID: "murals-sidebar-button",
            help: String(localized: "Mostrar ou ocultar os murais (⌃⌘S)", comment: "Dica do botão da barra lateral"),
            action: #selector(toggleSidebar)
        ) { [weak self] button, _ in
            guard let tabs = self?.tabs else { return }
            update(button, \.isEnabled, to: tabs.canToggleSidebar)
            update(
                button, \.toolTip,
                to: !tabs.canToggleSidebar
                    ? String(
                        localized: "A janela está estreita demais para mostrar os murais ao lado do mural",
                        comment: "Dica quando a janela não comporta a barra lateral")
                    : tabs.isSidebarVisible
                        ? String(localized: "Ocultar os murais (⌃⌘S)", comment: "Dica para ocultar a barra lateral")
                        : String(localized: "Mostrar todos os murais (⌃⌘S)", comment: "Dica para mostrar a barra lateral"))
        }
        // A paleta de "Personalizar Barra…" também pede itens, sem pô-los na barra: só a cópia da barra vira a referência que
        // o espaçador mede (a da paleta some ao fechá-la, e a barra deixaria de acompanhar a lista).
        if insertsIntoToolbar { sidebarButton = item.view as? NSButton }
        item.visibilityPriority = .user
        return item
    }

    // MARK: Borda da lista

    private func sidebarEdgeItem(insertsIntoToolbar: Bool) -> NSToolbarItem {
        let view = SidebarEdgeView()
        // A cópia da paleta de personalização não acompanha a lista nem ouve a janela.
        guard insertsIntoToolbar else { return .sidebarEdge(view: view) }
        view.onGeometryChange = { [weak self] in self?.updateSidebarEdge() }
        view.observe(mainWindow: mainWindow)
        edgeView = view
        let item = NSToolbarItem.sidebarEdge(view: view)
        edgeItem = item
        return item
    }

    /// Guarda o progresso da animação da lista e refaz a largura do espaçador.
    func setSidebarProgress(_ progress: Double) {
        sidebarProgress = progress
        updateSidebarEdge()
    }

    /// Refaz a largura do espaçador para o botão da lista encostar na borda (aberta) ou ficar junto aos semáforos (fechada).
    private func updateSidebarEdge() {
        guard let view = edgeView, let item = edgeItem, let mainWindow else { return }
        guard let button = sidebarButton, let toolbarWindow = button.window else { return }
        if !item.isHidden, let spacerMinX = view.screenMinX {
            let buttonMinX = toolbarWindow.convertToScreen(button.convert(button.bounds, to: nil)).minX
            // A largura vem do mesmo layout que as duas posições: a constante da restrição pode já ter mudado sem layout novo
            // (vários passos da animação seguidos), e misturar as duas gravaria um vão errado.
            let gap = buttonMinX - spacerMinX - view.bounds.width
            // Medida fora do esperado (item em transbordo, layout no meio): mantém a última boa.
            if (0...40).contains(gap) { measuredGap = gap }
            spacerOffset = spacerMinX - toolbarWindow.frame.minX
        }
        guard let spacerOffset else { return }
        let width = SidebarEdgeMetrics.spacerWidth(
            mainWindowMinX: mainWindow.frame.minX, progress: sidebarProgress, buttonWidth: button.frame.width,
            gap: measuredGap, spacerMinX: toolbarWindow.frame.minX + spacerOffset)
        // Mesmo com largura zero o item ocupa o espaçamento entre itens da barra (uns 28 pt), e o botão ficaria longe dos
        // semáforos com a lista fechada: abaixo de meio ponto o espaçador sai da barra e o botão volta ao lugar de sempre. A
        // largura vai antes de ele voltar, para o primeiro layout já nascer certo.
        let hides = width < 0.5
        if !hides { view.apply(width: width) }
        if item.isHidden != hides { item.isHidden = hides }
    }

    /// A faixa de abas como item elástico: só um mínimo e um máximo de largura, sem largura preferida. O sistema mede o item
    /// pelas restrições e reparte entre os dois o espaço que os outros itens deixam livre (uma largura preferida grande viraria
    /// o tamanho natural e mandaria a barra inteira para o menu de transbordo).
    private func tabStripItem() -> NSToolbarItem {
        let host = NSHostingView(rootView: BoardTabStrip(tabs: tabs).defaultAppStorage(AppearancePreferences.appDefaults))
        // Só a altura e o mínimo vêm do conteúdo; a largura é decisão da barra.
        host.sizingOptions = [.minSize]
        host.translatesAutoresizingMaskIntoConstraints = false
        host.setContentHuggingPriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate([
            host.widthAnchor.constraint(greaterThanOrEqualToConstant: BoardTabStrip.minimumWidth),
            host.widthAnchor.constraint(lessThanOrEqualToConstant: BoardTabStrip.maximumWidth),
            host.heightAnchor.constraint(equalToConstant: BoardTabStrip.itemHeight),
        ])
        let item = NSToolbarItem(itemIdentifier: .tabs)
        item.label = String(localized: "Abas", comment: "Nome da faixa de abas na barra de ferramentas")
        item.paletteLabel = String(localized: "Abas", comment: "Nome da faixa de abas na paleta de personalização")
        item.view = host
        item.visibilityPriority = .high
        return item
    }

    private func navigationItem(forward: Bool) -> NSToolbarItem {
        let title =
            forward
            ? String(localized: "Avançar", comment: "Ação de navegação para avançar")
            : String(localized: "Voltar", comment: "Ação de navegação para voltar")
        let help =
            forward
            ? String(localized: "Avançar na navegação (⌘])", comment: "Dica do botão de avançar na navegação")
            : String(localized: "Voltar na navegação (⌘[)", comment: "Dica do botão de voltar na navegação")
        let item = buttonItem(
            forward ? .navigateForward : .navigateBack, title: title,
            symbol: forward ? "chevron.forward" : "chevron.backward",
            accessibilityID: forward ? "toolbar-forward" : "toolbar-back", help: help,
            action: forward ? #selector(navigateForward) : #selector(navigateBack)
        ) { [weak self] button, _ in
            guard let tabs = self?.tabs else { return }
            update(button, \.isEnabled, to: forward ? tabs.canGoForward : tabs.canGoBack)
        }
        item.visibilityPriority = .standard
        return item
    }

    private func undoItem(redo: Bool) -> NSToolbarItem {
        let verb =
            redo
            ? String(localized: "Refazer", comment: "Ação de histórico para refazer")
            : String(localized: "Desfazer", comment: "Ação de histórico para desfazer")
        let defaultHelp =
            redo
            ? String(localized: "Refazer edição (⇧⌘Z)", comment: "Dica padrão do botão de refazer edição")
            : String(localized: "Desfazer edição (⌘Z)", comment: "Dica padrão do botão de desfazer edição")
        // Símbolo em círculo e posição separada dos chevrons de navegação deixam claro que se trata de desfazer edição, não voltar página.
        let item = buttonItem(
            redo ? .redo : .undo, title: verb,
            symbol: redo ? "arrow.uturn.forward.circle" : "arrow.uturn.backward.circle",
            accessibilityID: redo ? "toolbar-redo" : "toolbar-undo", help: defaultHelp,
            action: redo ? #selector(redoAction) : #selector(undoAction)
        ) { [weak self] button, _ in
            guard let self else { return }
            // Com a galeria na frente o mural da aba está escondido: o histórico não age nele.
            let can = redo ? undoState.canRedo : undoState.canUndo
            update(button, \.isEnabled, to: can && !tabs.showsGallery)
            let name = redo ? undoState.redoActionName : undoState.undoActionName
            update(
                button, \.toolTip,
                to: name.isEmpty
                    ? defaultHelp
                    : redo
                        ? String(localized: "Refazer \(name)", comment: "Dica para refazer a ação cujo nome vem do histórico")
                        : String(localized: "Desfazer \(name)", comment: "Dica para desfazer a ação cujo nome vem do histórico"))
        }
        item.visibilityPriority = .low
        return item
    }

    private func themeItem() -> NSToolbarItem {
        buttonItem(
            .theme, title: String(localized: "Tema", comment: "Nome do botão de tema do mural"),
            symbol: "paintpalette", accessibilityID: "toolbar-theme",
            help: String(localized: "Tema do mural", comment: "Dica do botão de tema do mural"),
            action: #selector(showTheme)
        ) { [weak self] button, _ in
            guard let tabs = self?.tabs else { return }
            update(button, \.isEnabled, to: tabs.canShowTheme)
            let theme = Self.themeDescription(tabs)
            update(button, \.toolTip, to: String(localized: "Tema do mural: \(theme)", comment: "Dica com o tema ativo do mural"))
            if button.accessibilityValue() as? String != theme { button.setAccessibilityValue(theme) }
        }
    }

    private func favoriteItem() -> NSToolbarItem {
        buttonItem(
            .favorite, title: String(localized: "Favorito", comment: "Nome do botão de favorito do mural"),
            symbol: "heart", accessibilityID: "toolbar-favorite",
            help: String(localized: "Adicionar aos favoritos", comment: "Dica para adicionar o mural aos favoritos"),
            action: #selector(toggleFavorite)
        ) { [weak self] button, _ in
            guard let self else { return }
            let state = tabs.favoriteState
            update(button, \.isEnabled, to: state.canToggle)
            // O rótulo não muda com o estado: o VoiceOver diz "Favorito, Sim" ou "Favorito, Não". O valor muda junto com o
            // coração e a dica: igual, nada a trocar (uma imagem nova refaria o layout da barra a cada evento).
            let value =
                state.isFavorite
                ? String(localized: "Sim", comment: "Valor de acessibilidade quando o mural é favorito")
                : String(localized: "Não", comment: "Valor de acessibilidade quando o mural não é favorito")
            guard button.accessibilityValue() as? String != value else { return }
            button.image = Self.symbol(
                state.isFavorite ? "heart.fill" : "heart",
                title: String(localized: "Favorito", comment: "Rótulo acessível do botão de favorito do mural"))
            button.toolTip =
                state.isFavorite
                ? String(localized: "Tirar dos favoritos", comment: "Dica para remover o mural dos favoritos")
                : String(localized: "Adicionar aos favoritos", comment: "Dica para adicionar o mural aos favoritos")
            button.setAccessibilityValue(value)
        }
    }

    private func infoItem() -> NSToolbarItem {
        buttonItem(
            .info, title: String(localized: "Informações do Mural", comment: "Nome do botão de informações do mural"),
            symbol: "info.circle", accessibilityID: "toolbar-info",
            help: String(localized: "Informações do mural", comment: "Dica do botão de informações do mural"),
            action: #selector(showInfo)
        ) { [weak self] button, _ in
            guard let tabs = self?.tabs else { return }
            update(button, \.isEnabled, to: tabs.canShowInfo)
        }
    }

    private func helpItem() -> NSToolbarItem {
        let item = buttonItem(
            .help, title: String(localized: "Tutorial", comment: "Nome do botão de tutorial"),
            symbol: "questionmark.circle", accessibilityID: "toolbar-help",
            help: String(localized: "Como usar o Buvard", comment: "Dica do botão de tutorial"),
            action: #selector(showTutorial)
        ) { _, item in
            // Quem desligou o botão nos Ajustes não o vê na barra; o item continua no conjunto, para a ordem não se perder.
            update(item, \.isHidden, to: !TutorialPreference.showsButton())
        }
        item.visibilityPriority = .low
        return item
    }

    #if DEBUG
    /// O Compartilhar do iCloud (a view SwiftUI de sempre, com o popover dela). Só aparece com mural salvo e sincronização ligada:
    /// a barra o esconde e o mostra (`applyHomeOrGalleryVisibility`), e o `onValidate` repete a regra enquanto ele está à mostra.
    private func iCloudShareItem() -> NSToolbarItem {
        let item = hostedItem(
            .iCloudShare, title: String(localized: "Compartilhar", comment: "Nome do botão para compartilhar pelo iCloud"),
            content: ICloudShareToolbarContent(tabs: tabs))
        item.visibilityPriority = .high
        if let validated = item as? ValidatedToolbarItem {
            validated.onValidate = { [weak self] item in update(item, \.isHidden, to: self?.tabs.shareTarget == nil) }
        }
        return item
    }
    #endif

    /// A casa leva de volta à galeria (o formato guardado). Ela toma o lugar de grade e lista enquanto um mural está na frente.
    private func homeItem() -> NSToolbarItem {
        let item = buttonItem(
            .home, title: String(localized: "Todos os Murais", comment: "Nome do botão que abre a galeria de murais"),
            symbol: "house", accessibilityID: "toolbar-home",
            help: String(localized: "Ver todos os murais", comment: "Dica do botão que abre a galeria de murais"),
            action: #selector(showAllBoards)
        ) { [weak self] _, item in
            let hidden = self?.tabs.hasVisibleBoard != true
            if item.isHidden != hidden { item.isHidden = hidden }
        }
        item.visibilityPriority = .standard
        return item
    }

    private func galleryItem(_ layout: BoardGalleryLayout) -> NSToolbarItem {
        let isGrid = layout == .grid
        let item = buttonItem(
            isGrid ? .galleryGrid : .galleryList,
            title: isGrid
                ? String(localized: "Galeria em Grade", comment: "Nome da opção de galeria em grade")
                : String(localized: "Galeria em Lista", comment: "Nome da opção de galeria em lista"),
            symbol: isGrid ? "square.grid.2x2" : "list.bullet", accessibilityID: isGrid ? "gallery-grid" : "gallery-list",
            help: isGrid
                ? String(localized: "Mostrar os murais em grade", comment: "Dica da opção de galeria em grade")
                : String(localized: "Mostrar os murais em lista", comment: "Dica da opção de galeria em lista"),
            action: isGrid ? #selector(toggleGalleryGrid) : #selector(toggleGalleryList)
        ) { [weak self] button, item in
            guard let self else { return }
            // Com um mural na frente a casa toma o lugar de grade e lista.
            if item.isHidden != tabs.hasVisibleBoard { item.isHidden = tabs.hasVisibleBoard }
            update(button, \.state, to: tabs.isGalleryShown(as: layout, stored: MuralTabs.storedGalleryLayout) ? .on : .off)
        }
        (item.view as? NSButton)?.setButtonType(.pushOnPushOff)
        item.visibilityPriority = .low
        return item
    }

    private func boardPickerItem() -> NSToolbarItem {
        let item = buttonItem(
            .boardPicker, title: String(localized: "Escolher Mural", comment: "Nome do botão para abrir o seletor de murais"),
            symbol: "rectangle.stack", accessibilityID: "toolbar-board-picker",
            help: String(localized: "Escolher mural para abrir (⇧⌘O)", comment: "Dica do botão para abrir o seletor de murais"),
            action: #selector(showBoardPicker))
        item.visibilityPriority = .standard
        return item
    }

    private func newBoardFolderItem() -> NSToolbarItem {
        let item = buttonItem(
            .newBoardFolder, title: String(localized: "Nova Pasta de Murais", comment: "Nome do botão para criar uma pasta de murais"),
            symbol: "folder.badge.plus", accessibilityID: "sidebar-new-folder",
            help: String(localized: "Nova pasta de murais na barra lateral", comment: "Dica do botão para criar uma pasta de murais"),
            action: #selector(newBoardFolder)
        ) { [weak self] button, _ in
            update(button, \.isEnabled, to: self?.tabs.organization.map { $0.isLoaded && !$0.isReadOnly } ?? false)
        }
        item.visibilityPriority = .low
        return item
    }

    private func newBoardItem() -> NSToolbarItem {
        let item = buttonItem(
            .newBoard, title: String(localized: "Novo Mural", comment: "Nome do botão para criar um mural"),
            symbol: "plus", accessibilityID: "new-board-button",
            help: String(localized: "Novo Mural (⌘N)", comment: "Dica do botão para criar um mural"), action: #selector(newBoard))
        item.visibilityPriority = .high
        return item
    }

    private func panelItem() -> NSToolbarItem {
        let item = buttonItem(
            .panel, title: String(localized: "Painel de Murais", comment: "Nome do botão para abrir o painel de murais"),
            symbol: "rectangle.on.rectangle", accessibilityID: "toolbar-panel",
            help: String(localized: "Abrir o painel de murais", comment: "Dica do botão para abrir o painel de murais"),
            action: #selector(showPanel))
        item.visibilityPriority = .low
        return item
    }

    private func fitItem() -> NSToolbarItem {
        buttonItem(
            .fit, title: String(localized: "Ajustar à Janela", comment: "Nome do botão para ajustar o mural à janela"),
            symbol: "arrow.up.left.and.arrow.down.right", accessibilityID: "toolbar-fit",
            help: String(localized: "Mostrar o mural inteiro na janela", comment: "Dica para ajustar o mural à janela"),
            action: #selector(fitToWindow)
        ) { [weak self] button, _ in
            guard let session = self?.tabs.selected?.session, self?.tabs.hasVisibleBoard == true else {
                update(button, \.isEnabled, to: false)
                return
            }
            update(button, \.isEnabled, to: session.restorationPhase == .ready && session.zoom.isInteractive)
        }
    }

    /// Liga e desliga o minimapa: a mesma preferência do menu Visualizar (`MinimapPreference`), que o minimapa lê sozinho.
    private func minimapItem() -> NSToolbarItem {
        let item = buttonItem(
            .minimap, title: String(localized: "Minimapa", comment: "Nome do botão do minimapa"),
            symbol: "map", accessibilityID: "toolbar-minimap",
            help: String(localized: "Mostrar ou ocultar o minimapa do mural", comment: "Dica do botão do minimapa"),
            action: #selector(toggleMinimap)
        ) { [weak self] button, _ in
            update(button, \.state, to: Self.showsMinimap ? .on : .off)
            update(button, \.isEnabled, to: self?.tabs.hasVisibleBoard == true)
        }
        (item.view as? NSButton)?.setButtonType(.pushOnPushOff)
        item.visibilityPriority = .low
        return item
    }

    /// O padrão (ligado) vale enquanto a pessoa não escolheu nada, como no `@AppStorage` do minimapa.
    private static var showsMinimap: Bool {
        AppearancePreferences.appDefaults.object(forKey: MinimapPreference.storageKey) as? Bool ?? true
    }

    private func magneticGridItem() -> NSToolbarItem {
        let item = buttonItem(
            .magneticGrid, title: String(localized: "Grade magnética"),
            symbol: "grid", accessibilityID: "toolbar-magnetic-grid",
            help: String(localized: "Mostrar a grade e alinhar cartões ao arrastá-los"),
            action: #selector(toggleMagneticGrid)
        ) { [weak self] button, _ in
            update(button, \.state, to: BoardGridPreference.isEnabled ? .on : .off)
            update(button, \.isEnabled, to: self?.tabs.hasVisibleBoard == true && self?.tabs.selected?.session.path.isEmpty == true)
        }
        (item.view as? NSButton)?.setButtonType(.pushOnPushOff)
        item.visibilityPriority = .low
        return item
    }

    private func newCardItem(note: Bool) -> NSToolbarItem {
        buttonItem(
            note ? .newNote : .newSticky,
            title: note
                ? String(localized: "Nova Nota", comment: "Nome do botão para criar uma nota")
                : String(localized: "Nova Nota Adesiva", comment: "Nome do botão para criar uma nota adesiva"),
            symbol: note ? "note.text" : "note", accessibilityID: note ? "toolbar-new-note" : "toolbar-new-sticky",
            help: note
                ? String(localized: "Criar uma nota no mural", comment: "Dica do botão para criar uma nota")
                : String(localized: "Criar uma nota adesiva no mural", comment: "Dica do botão para criar uma nota adesiva"),
            action: note ? #selector(newNote) : #selector(newSticky)
        ) { [weak self] button, _ in
            guard let tabs = self?.tabs else { return }
            update(button, \.isEnabled, to: tabs.hasVisibleBoard && (tabs.selected?.session.actions.canCreateContent ?? false))
        }
    }

    private func textEditorItem() -> NSToolbarItem {
        buttonItem(
            .textEditor, title: String(localized: "Editor de Texto", comment: "Nome do botão para abrir o editor de texto"),
            symbol: "square.and.pencil", accessibilityID: "toolbar-text-editor",
            help: String(localized: "Abrir o editor de texto", comment: "Dica do botão para abrir o editor de texto"),
            action: #selector(openTextEditor))
    }

    /// Automática, Clara ou Escura, como nos Ajustes: o menu marca a escolha atual.
    private func appearanceItem() -> NSToolbarItem {
        let item = NSMenuToolbarItem(itemIdentifier: .appearance)
        item.label = String(localized: "Aparência", comment: "Nome do botão de aparência")
        item.paletteLabel = String(localized: "Aparência", comment: "Nome do botão de aparência na paleta de personalização")
        item.toolTip = String(localized: "Aparência: Automática, Clara ou Escura", comment: "Dica do botão de aparência")
        item.image = Self.symbol(
            "circle.lefthalf.filled", title: String(localized: "Aparência", comment: "Rótulo acessível do botão de aparência"))
        item.showsIndicator = false
        let menu = NSMenu(title: String(localized: "Aparência", comment: "Título do menu de aparência"))
        for choice in AppAppearance.allCases {
            let entry = NSMenuItem(title: choice.title, action: #selector(chooseAppearance(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = choice.rawValue
            entry.image = Self.symbol(choice.symbolName, title: choice.title)
            entry.preferredImageVisibility = .visible
            menu.addItem(entry)
        }
        item.menu = menu
        return item
    }

    // MARK: Ações

    @objc private func toggleSidebar() { tabs.isSidebarVisible.toggle() }
    @objc private func navigateBack() { tabs.goBack() }
    @objc private func navigateForward() { tabs.goForward() }
    @objc private func undoAction() { undoState.undo() }
    @objc private func redoAction() { undoState.redo() }
    @objc private func newBoard() { tabs.requestNewBoard() }
    @objc private func newBoardFolder() { tabs.requestNewBoardFolder() }
    @objc private func showTutorial() { tabs.request = .tutorial }
    @objc private func showPanel() { MenuBarController.shared.presentCentered() }
    @objc private func fitToWindow() { tabs.selected?.session.zoom.fitToWindow() }
    @objc private func toggleMinimap() { AppearancePreferences.appDefaults.set(!Self.showsMinimap, forKey: MinimapPreference.storageKey) }
    @objc private func toggleMagneticGrid() { BoardGridPreference.isEnabled.toggle() }
    @objc private func newNote() { tabs.selected?.session.actions.newNote() }
    @objc private func newSticky() { tabs.selected?.session.actions.newSticky() }
    @objc private func openTextEditor() { EditorHelperLauncher.openEditor() }
    @objc private func showAllBoards() { tabs.setGalleryShown(true) }
    @objc private func toggleGalleryGrid() { tabs.toggleGallery(.grid) }
    @objc private func toggleGalleryList() { tabs.toggleGallery(.list) }

    @objc private func toggleFavorite() { tabs.toggleSelectedFavorite() }
    @objc private func exportBoardImage() { tabs.selected?.session.actions.exportImage() }
    @objc private func saveBoardCopy() { tabs.selected?.session.actions.saveCopy() }

    @objc private func zoomCommand(_ sender: NSMenuItem) {
        guard let zoom = tabs.selected?.session.zoom, let command = sender.representedObject as? ZoomCommand else { return }
        switch command {
        case .zoomIn: zoom.zoomIn()
        case .zoomOut: zoom.zoomOut()
        case .actualSize: zoom.actualSize()
        case .fitToWindow: zoom.fitToWindow()
        case .preset(let percent): zoom.setZoom(CGFloat(percent) / 100)
        }
    }

    @objc private func chooseAppearance(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = AppAppearance(rawValue: raw) else { return }
        AppearancePreferences.choose(choice)
    }

    /// O botão Escolher Mural e Arquivo › Escolher Mural… abrem o mesmo seletor visual de murais.
    @objc func showBoardPicker(_ sender: Any?) {
        present(item: .boardPicker) { [weak self] dismiss in
            if let tabs = self?.tabs {
                BoardPickerPopover(tabs: tabs, dismiss: dismiss)
            }
        }
    }

    /// O botão Tema e o comando Visualizar › Tema do Mural… abrem o mesmo popover.
    @objc func showTheme(_ sender: Any?) {
        guard let session = tabs.selected?.session else { return }
        present(item: .theme) { [weak self] dismiss in
            ThemePopover(session: session, store: .shared, dismiss: dismiss)
                .environment(self?.tabs)
        }
    }

    /// O botão Informações e o comando equivalente do menu abrem o mesmo popover.
    @objc func showInfo(_ sender: Any?) {
        guard let session = tabs.selected?.session else { return }
        present(item: .info) { _ in infoContent(for: session) }
    }

    func infoContent(for session: BoardWindowSession) -> some View {
        BoardInfoView(session: session, tabs: tabs)
            .environment(tabs)
            .environment(remoteContent)
    }

    /// Abre o popover do item (ou fecha, se já é ele que está aberto), com conteúdo SwiftUI.
    private func present<Content: View>(
        item identifier: NSToolbarItem.Identifier, @ViewBuilder content: (_ dismiss: @escaping () -> Void) -> Content
    ) {
        if let popover, popover.isShown {
            let wasSame = (popover.contentViewController as? PopoverHost)?.toolbarItemIdentifier == identifier
            closePopover()
            if wasSame { return }
        }
        let anchor = toolbar.isVisible ? toolbar.visibleItems?.first(where: { $0.itemIdentifier == identifier }) : nil
        // Pelo menu o botão pode não existir (tirado da barra pela personalização, ou barra oculta): o popover abre no topo do mural.
        guard anchor != nil || mainWindow?.contentView != nil else { return }
        let popover = NSPopover()
        popover.delegate = self
        popover.behavior = .transient
        let host = PopoverHost(
            rootView: AnyView(
                content { [weak popover] in popover?.performClose(nil) }.defaultAppStorage(AppearancePreferences.appDefaults)))
        host.toolbarItemIdentifier = identifier
        popover.contentViewController = host
        if let anchor {
            popover.show(relativeTo: anchor)
        } else if let view = mainWindow?.contentView {
            let top = NSRect(x: view.bounds.midX, y: view.isFlipped ? view.bounds.minY : view.bounds.maxY, width: 1, height: 1)
            popover.show(relativeTo: top, of: view, preferredEdge: view.isFlipped ? .maxY : .minY)
        }
        self.popover = popover
    }

    // MARK: Estado

    /// "Quente" quando o mural tem tema próprio; "Padrão (Neutro)" quando segue o app.
    private static func themeDescription(_ tabs: MuralTabs) -> String {
        if let name = tabs.selectedThemeName, let own = ThemePalette(rawValue: name) { return own.title }
        return String(
            localized: "Padrão (\(ThemeStore.shared.defaultPalette.title))",
            comment: "Descrição acessível do tema padrão ativo")
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(chooseAppearance(_:)) {
            let current = AppAppearance.stored(in: AppearancePreferences.store)
            menuItem.state = (menuItem.representedObject as? String) == current.rawValue ? .on : .off
        }
        // O item do » é uma cópia do botão: leva a marca de ligado e o mesmo habilitado (o `validate` do botão não chega a ele).
        switch menuItem.action {
        case #selector(toggleMinimap):
            menuItem.state = Self.showsMinimap ? .on : .off
            return tabs.hasVisibleBoard
        case #selector(toggleGalleryGrid):
            menuItem.state = tabs.isGalleryShown(as: .grid, stored: MuralTabs.storedGalleryLayout) ? .on : .off
            return !tabs.hasVisibleBoard
        case #selector(toggleGalleryList):
            menuItem.state = tabs.isGalleryShown(as: .list, stored: MuralTabs.storedGalleryLayout) ? .on : .off
            return !tabs.hasVisibleBoard
        // As cópias em menu do zoom e do compartilhar seguem a mesma regra das views do SwiftUI que elas representam.
        case #selector(zoomCommand(_:)):
            guard ZoomToolbarMenu.isEnabled(in: tabs) else { return false }
            guard case .preset(let percent)? = menuItem.representedObject as? ZoomCommand else { return true }
            // Abaixo do mínimo do mural o zoom não chega: o item fica desabilitado, como no menu do SwiftUI.
            return !ZoomToolbarMenu.isBelowMinimum(percent, minimum: tabs.selected?.session.zoom.minimumZoom)
        case #selector(exportBoardImage):
            return ShareExportToolbarMenu.isEnabled(in: tabs) && tabs.selected?.session.canExportImage == true
        case #selector(saveBoardCopy):
            return ShareExportToolbarMenu.isEnabled(in: tabs) && tabs.selected?.session.actions.canSaveCopy == true
        default:
            // Os demais botões: o item do » não é revalidado pela barra, então o habilitado vem do botão, validado agora.
            let validated = toolbar.items.compactMap { $0 as? ValidatedToolbarItem }
            if let item = validated.first(where: { ($0.view as? NSButton)?.action == menuItem.action }),
                let button = item.view as? NSButton
            {
                item.validate()
                return button.isEnabled
            }
        }
        return true
    }

    // MARK: Fábrica

    /// Um botão no estilo de barra, com identificador de acessibilidade próprio (os testes de interface o procuram) e o
    /// mesmo item no menu de transbordo. `validate` roda quando o sistema revalida a barra (a cada evento da janela).
    private func buttonItem(
        _ identifier: NSToolbarItem.Identifier, title: String, symbol: String, accessibilityID: String, help: String,
        action: Selector, validate: ((NSButton, NSToolbarItem) -> Void)? = nil
    ) -> NSToolbarItem {
        let image = Self.symbol(symbol, title: title)
        let button = NSButton(image: image, target: self, action: action)
        button.bezelStyle = .toolbar
        button.toolTip = help
        button.setAccessibilityLabel(title)
        button.setAccessibilityIdentifier(accessibilityID)
        let item = ValidatedToolbarItem(itemIdentifier: identifier)
        item.label = title
        item.paletteLabel = title
        item.toolTip = help
        item.view = button
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: "")
        menuItem.target = self
        menuItem.image = image
        menuItem.preferredImageVisibility = .visible
        item.menuFormRepresentation = menuItem
        if let validate { item.onValidate = { item in validate(button, item) } }
        return item
    }

    /// Uma view SwiftUI como item da barra, do tamanho dela.
    private func hostedItem<Content: View>(
        _ identifier: NSToolbarItem.Identifier, title: String, content: Content
    ) -> NSToolbarItem {
        let host = NSHostingView(rootView: content.environment(tabs).defaultAppStorage(AppearancePreferences.appDefaults))
        host.sizingOptions = [.intrinsicContentSize]
        let item = ValidatedToolbarItem(itemIdentifier: identifier)
        item.label = title
        item.paletteLabel = title
        item.view = host
        return item
    }

    /// Um menu do SwiftUI como item da barra. A view já abre pelo VoiceOver (a medida está em `ToolbarMenuAccessibilityTests`), mas
    /// não dá texto à barra: sem a dica e a forma em menu, o modo "só texto" e o menu » (item que não cabe) não têm o que mostrar.
    private func hostedMenuItem<Content: View>(
        _ identifier: NSToolbarItem.Identifier, title: String, help: String, menu: NSMenu, content: Content
    ) -> NSToolbarItem {
        let item = hostedItem(identifier, title: title, content: content)
        item.toolTip = help
        let form = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        form.submenu = menu
        item.menuFormRepresentation = form
        return item
    }

    /// Os comandos do zoom, com os mesmos nomes e a mesma ordem do menu de `ZoomToolbarMenu`.
    private enum ZoomCommand {
        case zoomIn, zoomOut, actualSize, fitToWindow
        case preset(Int)
    }

    private func zoomMenu() -> NSMenu {
        func entry(_ title: String, _ command: ZoomCommand) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: #selector(zoomCommand(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = command
            return entry
        }
        let menu = NSMenu(title: String(localized: "Zoom", comment: "Título do menu de zoom"))
        menu.addItem(entry(String(localized: "Aproximar", comment: "Comando de zoom para aproximar"), .zoomIn))
        menu.addItem(entry(String(localized: "Afastar", comment: "Comando de zoom para afastar"), .zoomOut))
        menu.addItem(entry(String(localized: "Tamanho Real", comment: "Comando de zoom para voltar ao tamanho real"), .actualSize))
        menu.addItem(entry(String(localized: "Ajustar à Janela", comment: "Comando de zoom para ajustar à janela"), .fitToWindow))
        menu.addItem(.separator())
        for preset in ZoomToolbarMenu.presets { menu.addItem(entry(ZoomToolbarMenu.percentText(preset), .preset(preset))) }
        return menu
    }

    // shortcut: faltam "Enviar Imagem…" e "Enviar Cópia…" (`ShareLink`, só no SwiftUI); levar para cá exige NSSharingServicePicker
    // e o arquivo preparado antes de abrir, se o menu » precisar deles.
    private func exportMenu() -> NSMenu {
        let menu = NSMenu(title: String(localized: "Compartilhar ou Exportar", comment: "Título do menu de compartilhar e exportar"))
        for (title, action) in [
            (String(localized: "Exportar como Imagem…", comment: "Comando para exportar o mural como imagem"), #selector(exportBoardImage)),
            (String(localized: "Salvar uma Cópia…", comment: "Comando para salvar uma cópia do mural"), #selector(saveBoardCopy)),
        ] {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            menu.addItem(entry)
        }
        return menu
    }

    private static func symbol(_ name: String, title: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: title) ?? NSImage()
    }
}

/// Grava só o que mudou. A barra valida os itens a cada evento do mouse, e uma gravação, mesmo de um valor igual (uma imagem
/// nova, a dica, a visibilidade), refaz o layout da barra inteira, com as views SwiftUI hospedadas nela.
private func update<Object: AnyObject, Value: Equatable>(
    _ object: Object, _ keyPath: ReferenceWritableKeyPath<Object, Value>, to value: Value
) {
    if object[keyPath: keyPath] != value { object[keyPath: keyPath] = value }
}

/// Um item da barra que se revalida sozinho. Para itens com view própria o sistema não liga nem desliga nada: ele chama
/// `validate()` de tempos em tempos, e o item pergunta ao modelo.
final class ValidatedToolbarItem: NSToolbarItem {
    var onValidate: ((ValidatedToolbarItem) -> Void)?

    override func validate() {
        onValidate?(self)
    }
}

/// O controlador do popover da barra, com o item a que ele pertence (para o mesmo botão abrir e fechar).
private final class PopoverHost: NSHostingController<AnyView> {
    var toolbarItemIdentifier: NSToolbarItem.Identifier?
}

#if DEBUG
/// O conteúdo do item do iCloud: o botão de sempre quando há o que compartilhar; sem isso, o mesmo botão, invisível e desabilitado (o
/// item fica escondido pela barra), para a hospedagem nunca começar com tamanho zero e medir o mesmo nos dois estados. O estilo e o
/// `fixedSize` repetem os de `ShareToolbarControl`; o teste de `ShareButtonLabelTests` mede o conteúdo hospedado nos dois estados.
private struct ICloudShareToolbarContent: View {
    let tabs: MuralTabs

    var body: some View {
        if let target = tabs.shareTarget {
            ShareToolbarControl(
                tab: target.tab, tabs: tabs, sync: target.sync, isPresented: Bindable(tabs).isSharePresented)
        } else {
            Button {
            } label: {
                ShareButtonLabel(symbolName: ShareButtonLabel.symbolNames[0], hasWarning: false)
            }
            .buttonStyle(.borderless)
            .fixedSize()
            .disabled(true)
            .hidden()
        }
    }
}
#endif

extension NSToolbarItem.Identifier {
    static let sidebar = Self("sidebar")
    static let navigateBack = Self("navigate-back")
    static let navigateForward = Self("navigate-forward")
    static let tabs = Self("tabs")
    static let zoom = Self("zoom")
    static let undo = Self("undo")
    static let redo = Self("redo")
    static let theme = Self("theme")
    static let favorite = Self("favorite")
    static let info = Self("info")
    static let export = Self("export")
    static let help = Self("help")
    static let iCloudShare = Self("icloud-share")
    static let home = Self("home")
    static let galleryGrid = Self("gallery-grid")
    static let galleryList = Self("gallery-list")
    static let boardPicker = Self("board-picker")
    static let newBoardFolder = Self("new-board-folder")
    static let newBoard = Self("new-board")
    static let panel = Self("panel")
    static let fit = Self("fit")
    static let minimap = Self("minimap")
    static let magneticGrid = Self("magnetic-grid")
    static let newNote = Self("new-note")
    static let newSticky = Self("new-sticky")
    static let textEditor = Self("text-editor")
    static let appearance = Self("appearance")
}
