import AppKit
import MuralEditorKit
import MuralKit
import SwiftUI

/// O conteúdo do painel da barra de menus: a vitrine de murais, a linha "Abrir editor de texto…" e, embaixo, a fileira de
/// saídas. A música que toca aparece como um selo na capa do mural de onde ela vem.
///
/// O teclado é do conteúdo (a vitrine e a linha do editor) e anda por etapas (``PanelStage``). Em todas, ←/→ trocam de
/// mural, letras procuram pelo nome e ⌘↩ abre o mural. Na vitrine, onde o painel abre, Return abre o mural do centro. Tab
/// realça a linha do editor, e nela Return abre o editor de texto. Tab e ⇧Tab alternam entre a vitrine e a linha, dando a
/// volta nas pontas (o realce nunca fica preso na linha); Esc volta à vitrine e, já nela, fecha o painel. A linha do
/// editor também abre com um clique, sem o Tab. Os botões do rodapé são só para o mouse.
struct MenuBarPanelView: View {
    let tabs: MuralTabs
    let model: MenuBarPanelModel
    /// O tocador, para o selo na capa do mural que toca.
    var playback: MusicPlayback = .shared
    /// Fecha o painel em que a vista está.
    ///
    /// Injetado, e não lido do ambiente: o painel é um `NSPanel` aberto pelo ícone, não uma cena do SwiftUI, e não há
    /// uma ação `dismiss` para ler.
    let close: @MainActor () -> Void
    /// Pede ao painel que tome a nova altura do conteúdo. Injetado pelo mesmo motivo de `close`: o painel é do AppKit e
    /// não acompanha o conteúdo sozinho. Chamado quando a lista carrega, que é quando a linha do editor aparece.
    let resize: @MainActor () -> Void
    /// Avisa que a pessoa terminou de arrastar o painel, para o lugar novo ser guardado. Injetado pelo mesmo motivo de
    /// `close`.
    let moved: @MainActor () -> Void

    @FocusState private var contentHasFocus: Bool

    /// Tudo o que muda a altura do conteúdo.
    private struct Layout: Equatable {
        let isLoaded: Bool
        let showsEditorRow: Bool
    }

    private var layout: Layout {
        Layout(isLoaded: model.isLoaded, showsEditorRow: showsEditorRow)
    }

    /// O ⇧Tab chega como o caractere de tabulação para trás do AppKit (`NSBackTabCharacter`).
    private static let backTab = KeyEquivalent("\u{19}")

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            Divider()
            footer
        }
        .frame(width: PanelMetrics.panelWidth)
        .background { PanelDragArea(onEnded: moved) }
        .task {
            await model.load()
            resize()
        }
    }

    // MARK: Conteúdo

    /// A vitrine, ou o que ocupa o lugar dela, e a linha do editor embaixo. A moldura da vitrine é a mesma em todos os
    /// estados, e a altura também, para ela não pular quando a lista termina de carregar; a linha, sempre à vista com
    /// murais, não muda a altura do painel ao Tab.
    ///
    /// O conteúdo tem um único foco para as etapas e comandos de capa; os botões do rodapé não entram na ordem de Tab.
    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            stage
                .frame(maxWidth: .infinity)
                .frame(height: BoardCoverflow.height)
                .padding(.top, PanelMetrics.contentPadding)
                .padding(.bottom, PanelMetrics.contentSpacing)
            if showsEditorRow {
                editorRow
            }
        }
        .focusable()
        .focused($contentHasFocus)
        .focusEffectDisabled()
        .onAppear { contentHasFocus = true }
        .onKeyPress(.leftArrow, phases: [.down, .repeat]) { _ in step(by: -1) }
        .onKeyPress(.rightArrow, phases: [.down, .repeat]) { _ in step(by: 1) }
        .onKeyPress(.return, phases: .down) { press in confirm(press) }
        .onKeyPress(keys: [.tab, Self.backTab], phases: .down) { press in tab(press) }
        .onKeyPress(characters: .alphanumerics, phases: .down) { press in type(press) }
        .onExitCommand { escape() }
        .onChange(of: layout) { resize() }
    }

    /// A linha do editor só aparece com murais na vitrine, como a etapa que a realça.
    private var showsEditorRow: Bool {
        model.isLoaded && model.loadError == nil && !model.entries.isEmpty
    }

    /// "Abrir editor de texto…", sempre à vista: Tab só a realça e Return, ou o clique, abre. Fora da ordem de foco do
    /// SwiftUI (`focusable(false)`): senão o foco iria ao botão e as etapas do contêiner deixariam de valer.
    private var editorRow: some View {
        PanelActionRow(
            symbolName: "square.and.pencil", title: String(localized: "Abrir editor de texto…"), isSelected: model.stage == .editor,
            help: String(localized: "Abrir o editor de texto, em branco"),
            accessibilityLabel: String(localized: "Abrir editor de texto"),
            accessibilityHint: String(
                localized: "Abre o editor de texto, em branco. Se ele já estiver aberto com texto, só o traz para a frente."),
            action: openEditor
        )
        .focusable(false)
        .accessibilityIdentifier("menu-bar-open-editor")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, PanelMetrics.contentPadding)
        .padding(.bottom, PanelMetrics.contentSpacing)
    }

    @ViewBuilder
    private var stage: some View {
        if let error = model.loadError {
            ContentUnavailableView {
                Label("Não foi possível ler os murais", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Tentar novamente") { Task { await model.load() } }
                    .disabled(model.isLoading)
            }
        } else if !model.isLoaded {
            Color.clear
        } else if model.entries.isEmpty {
            emptyLibrary
        } else {
            BoardCoverflow(
                entries: model.entries,
                selection: model.selection,
                covers: model.covers.images,
                nowPlaying: nowPlaying,
                onSelect: { model.select($0) },
                onOpen: { open($0) })
        }
    }

    /// A música que toca, para o selo da vitrine; `nil` sem música.
    private var nowPlaying: BoardCoverflow.NowPlaying? {
        guard let source = playback.source else { return nil }
        return BoardCoverflow.NowPlaying(boardID: source.boardID, phase: playback.phase(of: source.itemID))
    }

    private var emptyLibrary: some View {
        ContentUnavailableView {
            Label("Nenhum mural ainda", systemImage: "rectangle.on.rectangle")
        } description: {
            Text("Crie um mural para abri-lo daqui.")
        } actions: {
            Button("Novo mural…") {
                close()
                tabs.requestNewBoard()
            }
            .focusable(false)
            .accessibilityIdentifier("menu-bar-empty-new-board")
        }
    }

    // MARK: Teclado e abrir

    private func step(by offset: Int) -> KeyPress.Result {
        model.move(by: offset)
        return .handled
    }

    private func openSelection() -> KeyPress.Result {
        guard model.selectedEntry != nil else { return .ignored }
        open(model.selection)
        return .handled
    }

    /// Return abre o mural do centro na vitrine e o editor de texto na linha realçada. ⌘Return sempre abre o mural.
    private func confirm(_ press: KeyPress) -> KeyPress.Result {
        guard !press.modifiers.contains(.command), model.stage == .editor else { return openSelection() }
        openEditor()
        return .handled
    }

    /// Tab e ⇧Tab andam só entre as etapas do conteúdo (a volta nas pontas é do modelo). A tecla é sempre tratada, para o
    /// foco nunca chegar aos botões do rodapé.
    private func tab(_ press: KeyPress) -> KeyPress.Result {
        if press.key == Self.backTab || press.modifiers.contains(.shift) {
            model.retreatStage()
        } else {
            model.advanceStage()
        }
        return .handled
    }

    /// Esc volta à vitrine e, já nela, fecha o painel.
    private func escape() {
        guard !model.returnToBoards() else { return }
        close()
    }

    /// Fecha o painel e abre o editor de texto pelo caminho dos Ajustes: o Editor do Buvard (o app separado, que volta para a frente
    /// com o texto que tinha) ou a janela do Buvard, em branco se estava fechada.
    private func openEditor() {
        close()
        EditorHelperLauncher.openEditor()
    }

    /// Letras, e só elas: com ⌘, ⌃ ou ⌥ a tecla é de um atalho e segue adiante. O Shift não conta, nem o Caps Lock.
    private func type(_ press: KeyPress) -> KeyPress.Result {
        guard press.modifiers.subtracting([.shift, .capsLock]).isEmpty else { return .ignored }
        model.type(press.characters)
        return .handled
    }

    /// Fecha o painel e abre o mural no app. O mesmo caminho serve ao Return, ao ⌘↩ e ao clique na capa do centro.
    private func open(_ index: Int) {
        close()
        model.open(index, in: tabs)
    }

    // MARK: Rodapé

    /// A fileira de saídas.
    ///
    /// Os botões são só para o mouse: não entram na ordem de Tab. ⌘, abre os Ajustes.
    private var footer: some View {
        HStack {
            Button("Novo mural…", systemImage: "plus") {
                close()
                tabs.requestNewBoard()
            }
            .keyboardShortcut("n", modifiers: .command)
            .focusable(false)
            .help("Criar um mural novo (⌘N)")
            .accessibilityIdentifier("menu-bar-new-board")

            Button("Todos os murais", systemImage: "sidebar.left") {
                close()
                tabs.showAllMurals()
            }
            .keyboardShortcut("\\", modifiers: [.command, .shift])
            .focusable(false)
            .help("Mostrar a janela do Buvard com a lista de todos os murais (⇧⌘\\)")
            .accessibilityIdentifier("menu-bar-show-all")

            Spacer()

            // O que é raro (abrir ao iniciar a sessão, o atalho, o lugar do painel) fica nos Ajustes; sair mora aqui, ao lado deles.
            Button("Ajustes…", systemImage: "gearshape", action: openSettings)
                .labelStyle(.iconOnly)
                .keyboardShortcut(",", modifiers: .command)
                .focusable(false)
                .help("Ajustes do Buvard (⌘,)")
                .accessibilityIdentifier("menu-bar-settings")

            // Com o app só na barra de menus não há outra janela de onde sair; mesma ação da barra lateral e dos Ajustes.
            Button("Sair do Buvard", systemImage: "rectangle.portrait.and.arrow.right") {
                NSApplication.shared.terminate(nil)
            }
            .labelStyle(.iconOnly)
            .keyboardShortcut("q", modifiers: .command)
            .focusable(false)
            .help("Sair do Buvard (⌘Q)")
            .accessibilityIdentifier("menu-bar-quit")
        }
        .buttonStyle(.borderless)
        .padding(PanelMetrics.contentPadding)
    }

    /// Fecha o painel e abre os Ajustes, com o Buvard na frente.
    private func openSettings() {
        close()
        SettingsOpener.shared.open()
    }
}
