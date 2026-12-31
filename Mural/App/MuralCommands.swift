import AppKit
import MuralEditorKit
import MuralKit
import SwiftUI

/// Itens de menu do Buvard. O que é do mural aberto vai à aba focada (`FocusedBoardActions`); abas,
/// novo mural e importação vão às abas da janela (`MuralTabs`), que existem mesmo sem janela.
struct MuralCommands: Commands {
    let tabs: MuralTabs

    @FocusedValue(CanvasZoomController.self) private var zoom
    /// Zoom da página do cartão aberta; quando existe, tem a vez sobre o do mural (que nesse caso já é `nil`).
    @FocusedValue(DetailZoomController.self) private var detailZoom
    /// Painel de leitura do PDF aberto; `nil` fora de uma página de PDF.
    @FocusedValue(ReadingTools.self) private var reading
    /// Duas páginas lado a lado no PDF; a mesma preferência do botão da pílula de zoom.
    @AppStorage(ReadingTools.twoPagesKey, store: AppearancePreferences.appDefaults) private var pdfTwoPages = false
    @FocusedValue(FocusedBoardActions.self) private var actions
    @FocusedValue(\.markdownFormatting) private var formatting
    /// `true` enquanto a janela principal (a que tem a barra de ferramentas) está em foco.
    @FocusedValue(\.customizableToolbarAvailable) private var toolbarAvailable
    /// A mesma preferência do minimapa; o menu a liga e desliga. Sem atalho: os que fazem sentido já têm dono.
    @AppStorage(MinimapPreference.storageKey, store: AppearancePreferences.appDefaults) private var showsMinimap = true
    @AppStorage(BoardGridPreference.storageKey, store: AppearancePreferences.appDefaults) private var showsMagneticGrid = false
    /// A mesma preferência do grupo de filtros da barra flutuante.
    @AppStorage(BoardFiltersPreference.storageKey, store: AppearancePreferences.appDefaults) private var showsFilters = true
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    /// ⌘W fecha a aba, como no Safari; fora da janela do Buvard (um painel, por exemplo), fecha o que está na frente.
    private func closeTab() {
        if let key = NSApp.keyWindow, key !== tabs.window {
            key.performClose(nil)
        } else {
            tabs.closeGalleryOrSelected()
        }
    }

    #if DEBUG
    /// Arquivo › Preparar o Esquema do iCloud…: grava o esquema de exemplo no iCloud de desenvolvimento e avisa o resultado
    /// (`CloudSyncController.prepareSchema()`). Não existe nas compilações de distribuição.
    private func prepareCloudSchema() {
        guard let sync = CloudSyncController.current else { return }
        Task {
            do {
                try await sync.prepareSchema()
                sync.postSchemaNotice(
                    "O esquema foi gravado no ambiente de desenvolvimento. "
                        + "Publique-o em produção no CloudKit Console (Deploy Schema Changes).")
            } catch {
                sync.postSchemaNotice("Não foi possível preparar o esquema: \(ErrorMessage.message(for: error))")
            }
        }
    }
    #endif

    private func registerOpenersIfNeeded() {
        guard tabs.openMainWindow == nil else { return }
        // Os comandos existem mesmo sem janelas: daqui as abas e o delegate conseguem abrir a janela.
        tabs.registerWindowOpener { [openWindow] in openWindow(id: MuralWindowView.sceneID) }
        MainWindowOpener.shared.register { [tabs] in tabs.showWindow() }
        // A engrenagem do painel da barra de menus é do AppKit e abre os Ajustes por aqui.
        SettingsOpener.shared.register { [openSettings] in openSettings() }
        // O painel da barra de menus também abre o editor de texto por aqui.
        TextEditorOpener.shared.register { [openWindow] in openWindow(id: TextEditorWindow.sceneID) }
        PasteDestinationOpener.shared.register { [openWindow] in openWindow(id: PasteDestinationWindow.sceneID) }
    }

    var body: some Commands {
        let _ = registerOpenersIfNeeded()
        CommandGroup(after: .appInfo) {
            // Começa desligada; o mesmo estado da aba Geral dos Ajustes. O estado é lido aqui, e
            // não dentro do `Binding`, para o menu acompanhar a mudança.
            let loginItem = LoginItemModel.shared
            let isOn = loginItem.isOn
            Toggle("Abrir ao Iniciar Sessão", isOn: Binding(get: { isOn }, set: { loginItem.setOn($0) }))
        }
        CommandGroup(replacing: .newItem) {
            Button("Novo Mural…") { tabs.requestNewBoard() }
                .keyboardShortcut("n", modifiers: .command)
            // Sem atalho: ⇧⌘N, ⌥⌘N e ⌃⌘N já criam card, sticker e pasta de cartões dentro do mural.
            Button("Nova Pasta de Murais…") { tabs.requestNewBoardFolder() }
                .disabled(!(tabs.organization.map { $0.isLoaded && !$0.isReadOnly } ?? false))
        }
        CommandGroup(after: .newItem) {
            Section {
                Button("Nova Nota", action: { actions?.newNote() })
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .disabled(!(actions?.canCreateContent ?? false))
                Button("Nova Nota Adesiva", action: { actions?.newSticky() })
                    .keyboardShortcut("n", modifiers: [.command, .option])
                    .disabled(!(actions?.canCreateContent ?? false))
                Button("Nova Tabela", action: { actions?.newTable() })
                    .disabled(!(actions?.canCreateContent ?? false))
                if NumberKitAccess.isUnlocked {
                    Button("Nova Função", action: { actions?.newPlot() })
                        .disabled(!(actions?.canCreateContent ?? false))
                }
                // ⌃⌘N, como a pasta do Finder: ⇧⌘N e ⌥⌘N já criam card e sticker.
                Button("Nova Pasta de Cartões…", action: { actions?.newFolder() })
                    .keyboardShortcut("n", modifiers: [.command, .control])
                    .disabled(!(actions?.canCreateFolder ?? false))
            }
        }
        CommandGroup(replacing: .importExport) {
            Button("Escolher Mural…") { tabs.windowToolbar?.showBoardPicker(nil) }
                .keyboardShortcut("o", modifiers: [.command, .shift])
                .disabled(toolbarAvailable != true)
            Button("Abrir Mural…") { tabs.requestOpenPackage() }
                .keyboardShortcut("o", modifiers: .command)
            Button("Adicionar Arquivos…", action: { actions?.addFiles() })
                .keyboardShortcut("i", modifiers: [.command, .shift])
                .disabled(!(actions?.canAddFiles ?? false))
            Button("Adicionar Links…", action: { actions?.addLinks() })
                .disabled(!(actions?.canCreateContent ?? false))
            Button("Adicionar do app Lembretes…", action: { actions?.addReminders() })
                .disabled(!(actions?.canCreateContent ?? false))
            // Sem checar se o app Calendário está instalado: a folha usa o EventKit e não depende dele.
            Button("Adicionar do app Calendário…", action: { actions?.addFromApp(.calendar) })
                .disabled(!(actions?.canCreateContent ?? false))
            // A busca de livros usa a rede e não depende do app estar instalado para criar o cartão.
            Button("Adicionar Livro…", action: { actions?.addFromApp(.books) })
                .disabled(!(actions?.canCreateContent ?? false))
            // O painel de arquivos escolhe vCards exportados do app Contatos; não depende do app estar aberto.
            Button("Adicionar Contato…", action: { actions?.addFromApp(.contacts) })
                .disabled(!(actions?.canCreateContent ?? false))
            Menu("Adicionar de App") {
                // O Livros e o Contatos já têm item logo acima, como o Calendário.
                ForEach(AppleApp.creationSources.filter { $0 != .books && $0 != .contacts }) { app in
                    Button("Adicionar do app \(AppleAppCatalog.shared.displayName(for: app))…", systemImage: app.symbol) {
                        actions?.addFromApp(app)
                    }
                    .disabled(!(actions?.canCreateContent ?? false) || !AppleAppCatalog.shared.isInstalled(app))
                }
            }
        }
        CommandGroup(replacing: .saveItem) {
            // Este grupo também traz o "Fechar" do macOS; ao substituí-lo, o ⌘W sumia.
            Button("Fechar Aba", action: closeTab)
                .keyboardShortcut("w", modifiers: .command)
            Button("Fechar Janela") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            Divider()
            Button("Salvar Mural…", action: { actions?.saveDraft() })
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!(actions?.canSaveDraft ?? false))
            Button("Salvar uma Cópia…", action: { actions?.saveCopy() })
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(!(actions?.canSaveCopy ?? false))
            Button("Exportar como Imagem…", action: { actions?.exportImage() })
                .disabled(!(actions?.canExportImage ?? false))
            let noteTargets = actions?.noteExportTargetIDs ?? []
            Menu("Exportar Markdown") {
                Button("Selecionar Notas e Pré-visualizar…") { actions?.session?.isMarkdownExportPresented = true }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(!(actions?.canExportImage ?? false))
                Button("Exportar Seleção…") { actions?.exportNotes(noteTargets) }
                    .disabled(noteTargets.isEmpty)
                Divider()
                Button("Copiar como Markdown") { actions?.noteExportTargetID.map { actions?.copyNoteAsMarkdown($0) } }
                    .disabled(noteTargets.count != 1)
            }
            Button("Exportar Nota como PDF…") { actions?.noteExportTargetID.map { actions?.exportNote($0, format: .pdf) } }
                .disabled(noteTargets.count != 1)
            Divider()
            Button("Renomear Mural…", action: { actions?.rename() })
                .disabled(!(actions?.canRename ?? false))
            // Os mesmos botões Favorito e Informações da barra da janela, com a mesma regra de habilitado (`MuralTabs+Toolbar`).
            let favorite = tabs.favoriteState
            Button(favorite.isFavorite ? "Tirar dos Favoritos" : "Adicionar aos Favoritos") { tabs.toggleSelectedFavorite() }
                .disabled(!favorite.canToggle)
            Button("Informações do Mural…") { tabs.windowToolbar?.showInfo(nil) }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(toolbarAvailable != true || !tabs.canShowInfo)
            #if DEBUG
            if tabs.cloudSync()?.isEnabled == true {
                Button("Compartilhar…") { tabs.requestShareSelected() }
                    .disabled(!tabs.canShareSelected)
                    .help("Disponível quando o mural da aba ativa terminar de abrir.")
            }
            if tabs.cloudSync()?.mode == .cloudKit {
                Button("Preparar o Esquema do iCloud…", action: prepareCloudSchema)
            }
            #endif
            Button(BoardDeletionRequest.menuTitle(role: tabs.role(for: tabs.selected?.session.cloud))) {
                Task { await tabs.requestDeleteSelected() }
            }
            .disabled(!tabs.hasVisibleBoard)
            // Os três itens de manutenção (gravação que falhou, exemplo e rascunhos esquecidos) num submenu só, para o Arquivo
            // mostrar o que a pessoa usa todo dia.
            Menu("Rascunhos") {
                Button("Tentar Gravar Novamente", action: { actions?.retryFlush() })
                    .disabled(!(actions?.canRetryFlush ?? false))
                Button("Retomar Rascunho de Exemplo") { Task { await tabs.resumeDraft() } }
                    .disabled(!tabs.resumeDraftAvailable)
                Button("Revisar Rascunhos de Janelas Fechadas…") {
                    OpenBoardSessions.shared.reviewRetainedDrafts()
                }
            }
        }
        CommandGroup(replacing: .sidebar) {
            Button(tabs.isSidebarVisible ? "Ocultar Barra Lateral" : "Mostrar Barra Lateral") {
                tabs.isSidebarVisible.toggle()
            }
            .disabled(!tabs.canToggleSidebar)
            .keyboardShortcut("s", modifiers: [.command, .control])
            // Mostra a lista se estiver escondida, volta ao modo Murais e põe o cursor no campo de busca.
            Button("Buscar nos Murais") { tabs.focusSearchField() }
                .disabled(!tabs.canToggleSidebar)
                .keyboardShortcut("f", modifiers: [.command, .option])
            // Painel flutuante com busca aproximada sobre murais, cartões do mural aberto e comandos. Só com a janela do Buvard em
            // foco: o painel mora nela.
            // Com uma nota em edição, ⌘K é do link (Formatar › Link…), como nos editores do sistema; o item segue no menu e na barra.
            Button("Abrir Rápido…") { tabs.presentQuickOpen() }
                .disabled(!(toolbarAvailable ?? false))
                .keyboardShortcut(formatting == nil ? KeyboardShortcut("k", modifiers: .command) : nil)
        }
        CommandGroup(after: .toolbar) {
            // O sistema não põe este item no menu Visualizar desta janela (só no menu de contexto da barra): o comando abre o
            // mesmo painel de personalização da barra de ferramentas.
            Button("Personalizar Barra de Ferramentas…") { tabs.window?.toolbar?.runCustomizationPalette(nil) }
                .disabled(!(toolbarAvailable ?? false))
            // Como "Mostrar Todas as Abas" do Safari: a janela com a barra lateral de murais.
            Button("Mostrar Todos os Murais") { tabs.showAllMurals() }
                .keyboardShortcut("\\", modifiers: [.command, .shift])
            Section {
                // Navegação estilo navegador: alterna entre murais, galeria, pastas e páginas de cartão.
                Button("Voltar") { tabs.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(toolbarAvailable != true || !tabs.canGoBack)
                Button("Avançar") { tabs.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(toolbarAvailable != true || !tabs.canGoForward)
            }
            Section {
                // Com uma página aberta, ⌘= ⌘− ⌘0 ampliam o texto, a foto ou o PDF dela; no mural, o próprio mural.
                Button("Aproximar") {
                    if let detailZoom { detailZoom.zoomIn() } else { zoom?.zoomIn() }
                }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(detailZoom.map { !$0.canZoomIn } ?? (zoom == nil))
                Button("Afastar") {
                    if let detailZoom { detailZoom.zoomOut() } else { zoom?.zoomOut() }
                }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(detailZoom.map { !$0.canZoomOut } ?? (zoom == nil))
                Button("Tamanho Real") {
                    if let detailZoom { detailZoom.actualSize() } else { zoom?.actualSize() }
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(detailZoom == nil && zoom == nil)
                // Só do texto da página (nota, lista, lembrete, contato): leva o zoom à escala em que a coluna ocupa a largura útil.
                Button("Ajustar à Largura") { detailZoom?.fitTextWidth() }
                    .disabled(!(detailZoom?.canFitTextWidth ?? false))
                // Só do mural: a página tem o "Ajustar" na pílula de zoom.
                Button("Ajustar à Janela") { zoom?.fitToWindow() }
                    .keyboardShortcut("9", modifiers: .command)
                    .disabled(zoom == nil)
                // Só do mural, como o zoom dele: com uma página ou pasta aberta o minimapa não existe.
                Button(showsMinimap ? "Ocultar Minimapa" : "Mostrar Minimapa") { showsMinimap.toggle() }
                    .disabled(zoom == nil)
                // Guias visuais e encaixe no canvas pertencem ao menu Visualizar (Apple HIG).
                Toggle("Grade magnética", isOn: $showsMagneticGrid)
                    .disabled(zoom == nil)
                // Ocultar também limpa o destaque desta janela: o grupo só fica à vista enquanto houver filtro ativo.
                Button(showsFilters ? "Ocultar Filtros" : "Mostrar Filtros") {
                    let hides = showsFilters
                    showsFilters = !hides
                    if hides { actions?.clearFilters() }
                }
                .disabled(!(actions?.canFilter ?? false))
                // O mesmo destaque dos botões da barra, para quem a escondeu ou prefere o menu. Com a barra oculta, destacar pelo
                // menu traz o grupo de volta enquanto o filtro durar (onde há filtro ativo, há controle à vista); a marca mostra o ligado.
                if actions?.canFilter == true {
                    Menu("Destacar") {
                        ForEach(actions?.availableFilters ?? []) { option in
                            Toggle(
                                option.title, systemImage: option.symbol,
                                isOn: Binding(get: { actions?.filter == option }, set: { _ in actions?.toggleFilter(option) }))
                        }
                        Divider()
                        Menu("Cor") {
                            ForEach(TagColor.allCases) { color in
                                Toggle(
                                    color.displayName,
                                    isOn: Binding(
                                        get: { actions?.colorFilter == color }, set: { _ in actions?.toggleColorFilter(color) }))
                            }
                            Divider()
                            Toggle(
                                "Todas as Cores",
                                isOn: Binding(get: { actions?.colorFilter == nil }, set: { _ in actions?.toggleColorFilter(nil) }))
                        }
                    }
                } else {
                    Button("Destacar") {}
                        .disabled(true)
                }
            }
            Section {
                // Só com um PDF ou um livro aberto: o painel (sumário e busca); as duas páginas, só no PDF.
                Button(reading?.isPanelOpen == true ? "Ocultar Painel de Leitura" : "Mostrar Painel de Leitura") {
                    reading?.togglePanel()
                }
                .keyboardShortcut("i", modifiers: [.command, .control])
                .disabled(reading == nil)
                Button(pdfTwoPages ? "Mostrar Uma Página" : "Mostrar Duas Páginas") { pdfTwoPages.toggle() }
                    .disabled(!(reading?.canToggleTwoPages ?? false))
            }
            Section {
                // Mosaico como num gerenciador de janelas; ⌘Z devolve os cartões.
                Button("Organizar Mural", systemImage: "rectangle.split.2x2", action: { actions?.tileBoard() })
                    .keyboardShortcut("o", modifiers: [.command, .control])
                    .disabled(!(actions?.canTileBoard ?? false))
            }
        }
        // ⌘V numa tabela copiada do Excel cria um cartão de tabela; este mantém o texto como texto. Sem atalho: ⌥⇧⌘V é o "Colar e
        // Combinar Estilo" dos campos de texto.
        CommandGroup(after: .pasteboard) {
            Button("Colar como Nota", systemImage: "text.document") { actions?.pasteAsNote() }
                .disabled(!(actions?.canCreateContent ?? false))
        }
        // Reserva os atalhos de busca para o mural ou o painel de leitura quando podem atendê-los.
        CommandGroup(before: .textEditing) {
            let canSearch = reading != nil || actions?.canMark == true
            let canStepThroughResults = reading?.hasResults == true
            // Com um PDF aberto, busca nele; no mural (ou numa pasta), busca só neste mural. Na página de um texto o item fica
            // apagado, e o ⌘F segue para a busca do editor.
            Button("Buscar…") {
                if let reading { reading.beginSearch() } else { tabs.searchInSelectedBoard() }
            }
            .keyboardShortcut(canSearch ? KeyboardShortcut("f", modifiers: .command) : nil)
            .disabled(!canSearch)
            Button("Buscar Próximo") { reading?.nextResult() }
                .keyboardShortcut(canStepThroughResults ? KeyboardShortcut("g", modifiers: .command) : nil)
                .disabled(!canStepThroughResults)
            Button("Buscar Anterior") { reading?.previousResult() }
                .keyboardShortcut(canStepThroughResults ? KeyboardShortcut("g", modifiers: [.command, .shift]) : nil)
                .disabled(!canStepThroughResults)
            Divider()
        }
        // As formatações, o Inserir e o "Colar no Mural…" do editor de texto, os mesmos botões da barra dele; valem com a janela dele
        // em foco.
        TextEditorMenuCommands()
        ToolbarEquivalentCommands(tabs: tabs)
        CommandGroup(before: .windowArrangement) {
            let canSwitchTabs = toolbarAvailable == true && tabs.tabs.count > 1
            Button("Mostrar Aba Seguinte") { tabs.selectNext() }
                .keyboardShortcut(canSwitchTabs ? KeyboardShortcut(.tab, modifiers: .control) : nil)
                .disabled(!canSwitchTabs)
            Button("Mostrar Aba Anterior") { tabs.selectPrevious() }
                .keyboardShortcut(canSwitchTabs ? KeyboardShortcut(.tab, modifiers: [.control, .shift]) : nil)
                .disabled(!canSwitchTabs)
            Divider()
            // O mesmo painel do ícone na barra de menus, aberto no meio da tela.
            Button("Abrir Painel de Murais") { MenuBarController.shared.presentCentered() }
            // O Editor do Buvard (app separado) ou a janela do editor no Mural, conforme os Ajustes.
            Button("Abrir Editor de Texto") { EditorHelperLauncher.showEditor() }
            Divider()
        }
        // O app não tem Livro de Ajuda: o item padrão "Ajuda do Buvard" ficava apagado. Aqui ele abre o tutorial.
        CommandGroup(replacing: .help) {
            Button("Ajuda do Buvard") { tabs.requestTutorial() }
                .keyboardShortcut("?", modifiers: .command)
            // A tela da primeira abertura, a qualquer momento.
            Button("Boas-vindas ao Buvard") {
                WelcomeRequests.shared.request()
                tabs.showWindow()
            }
            .accessibilityIdentifier("help-welcome")
            Divider()
            // A diretriz 5.1.1(i) da App Store pede o link da política de privacidade também dentro do app.
            Button("Política de Privacidade") { NSWorkspace.shared.open(AppLinks.privacyPolicy) }
                .accessibilityIdentifier("help-privacy-policy")
            Button("Suporte do Buvard") { NSWorkspace.shared.open(AppLinks.support) }
                .accessibilityIdentifier("help-support")
        }
        CommandMenu("Cartão") {
            Toggle(
                "Marcar Cartões",
                isOn: Binding(get: { actions?.isMarking ?? false }, set: { _ in actions?.toggleMarking() })
            )
            .keyboardShortcut("m", modifiers: [.command, .shift])
            .disabled(!(actions?.canMark ?? false))
            if actions?.hasMarkedCards == true && actions?.canCreateContent == true {
                Menu("Cor") {
                    ForEach(TagColor.allCases) { color in
                        Button(color.displayName) { actions?.colorMarked(color) }
                    }
                    Divider()
                    Button("Remover Cor") { actions?.colorMarked(nil) }
                }
            } else {
                Button("Cor") {}
                    .disabled(true)
            }
            // Sem atalho: as combinações livres com L não dizem "ligar" a ninguém, e o menu basta para uma ação de dois cartões.
            Button("Ligar Marcados") { actions?.connectMarked() }
                .disabled(!(actions?.canConnectMarked ?? false))
            // Os marcados também vão para uma pasta sem arrasto (VoiceOver, Controle por Voz); sem marcados ou sem pasta que os aceite
            // o item fica apagado.
            let folders = actions?.markedFolderDestinations ?? []
            if folders.isEmpty {
                Button("Mover Marcados para a Pasta") {}
                    .disabled(true)
            } else {
                Menu("Mover Marcados para a Pasta") {
                    ForEach(folders) { folder in
                        Button(folder.title) { actions?.moveMarked(to: folder) }
                    }
                }
            }
        }
        CommandMenu("Desenhar") {
            DrawMenuContent(actions: actions)
        }
        CommandMenu("Formatar") {
            // Os estilos do Markdown e a fonte, com o foco no editor de texto ou numa nota em edição (os mesmos da barra do editor).
            MarkdownFormatMenuContent(formatting: formatting)
            PDFHighlightMenuContent(highlights: reading?.highlights)
        }
    }
}
