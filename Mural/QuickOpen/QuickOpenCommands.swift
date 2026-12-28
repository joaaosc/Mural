import Foundation
import MuralKit

/// Os comandos do app que o Abrir Rápido oferece: os do menu que fazem sentido sem um alvo na tela, com o mesmo atalho e a mesma
/// regra de habilitado do item de menu. Os do mural da frente passam pelas `FocusedBoardActions` da aba; os da janela, por
/// `MuralTabs`.
enum QuickOpenCommands {
    static func items(for tabs: MuralTabs) -> [QuickOpenItem] {
        let actions = tabs.selected?.session.actions
        var result: [QuickOpenItem] = []

        /// Só entra o comando que o menu deixaria habilitado agora.
        func add(
            _ id: String, _ title: LocalizedStringResource, symbol: String, shortcut: String? = nil, when isAvailable: Bool = true,
            action: @escaping @MainActor () -> Void
        ) {
            guard isAvailable else { return }
            result.append(
                QuickOpenItem(
                    id: "command-\(id)", kind: .command, title: String(localized: title), symbol: symbol, shortcut: shortcut,
                    action: action))
        }

        add("new-board", "Novo Mural…", symbol: "plus.rectangle.on.rectangle", shortcut: "⌘N") { tabs.requestNewBoard() }
        add("open-package", "Abrir Mural…", symbol: "tray.and.arrow.down", shortcut: "⌘O") { tabs.requestOpenPackage() }
        add(
            "new-board-folder", "Nova Pasta de Murais…", symbol: "folder.badge.plus",
            when: tabs.organization.map { $0.isLoaded && !$0.isReadOnly } ?? false
        ) { tabs.requestNewBoardFolder() }
        add(
            "new-note", "Nova Nota", symbol: "text.document", shortcut: "⇧⌘N", when: actions?.canCreateContent ?? false
        ) { actions?.newNote() }
        add(
            "new-sticky", "Nova Nota Adesiva", symbol: "square.text.square", shortcut: "⌥⌘N", when: actions?.canCreateContent ?? false
        ) { actions?.newSticky() }
        add("new-table", "Nova Tabela", symbol: ItemKind.table.creationSymbol, when: actions?.canCreateContent ?? false) {
            actions?.newTable()
        }
        if NumberKitAccess.isUnlocked {
            add("new-plot", "Nova Função", symbol: ItemKind.plot.creationSymbol, when: actions?.canCreateContent ?? false) {
                actions?.newPlot()
            }
        }
        add("new-folder", "Nova Pasta de Cartões…", symbol: "folder.badge.plus", shortcut: "⌃⌘N", when: actions?.canCreateFolder ?? false) {
            actions?.newFolder()
        }
        add("add-files", "Adicionar Arquivos…", symbol: "plus.circle", shortcut: "⇧⌘I", when: actions?.canAddFiles ?? false) {
            actions?.addFiles()
        }
        add("add-reminders", "Adicionar do app Lembretes…", symbol: "checklist.checked", when: actions?.canCreateContent ?? false) {
            actions?.addReminders()
        }
        add("rename", "Renomear Mural…", symbol: "pencil", when: actions?.canRename ?? false) { actions?.rename() }
        add("save-draft", "Salvar Mural…", symbol: "square.and.arrow.down", shortcut: "⌘S", when: actions?.canSaveDraft ?? false) {
            actions?.saveDraft()
        }
        add("save-copy", "Salvar uma Cópia…", symbol: "square.on.square", shortcut: "⇧⌘S", when: actions?.canSaveCopy ?? false) {
            actions?.saveCopy()
        }
        add("export-image", "Exportar como Imagem…", symbol: "photo", when: actions?.canExportImage ?? false) {
            actions?.exportImage()
        }
        add(
            "tile-board", "Organizar Mural", symbol: "rectangle.split.2x2", shortcut: "⌃⌘O", when: actions?.canTileBoard ?? false
        ) { actions?.tileBoard() }
        add("mark-cards", "Marcar Cartões", symbol: "checkmark.circle", shortcut: "⇧⌘M", when: actions?.canMark ?? false) {
            actions?.toggleMarking()
        }
        add("connect-marked", "Ligar Marcados", symbol: "link", when: actions?.canConnectMarked ?? false) {
            actions?.connectMarked()
        }
        add(
            "toggle-sidebar", tabs.isSidebarVisible ? "Ocultar Barra Lateral" : "Mostrar Barra Lateral", symbol: "sidebar.left",
            shortcut: "⌃⌘S", when: tabs.canToggleSidebar
        ) { tabs.isSidebarVisible.toggle() }
        add("search-boards", "Buscar nos Murais", symbol: "magnifyingglass", shortcut: "⌥⌘F", when: tabs.canToggleSidebar) {
            tabs.focusSearchField()
        }
        add("show-all-boards", "Mostrar Todos os Murais", symbol: "square.grid.2x2", shortcut: "⇧⌘\\") { tabs.showAllMurals() }
        add("close-tab", "Fechar Aba", symbol: "xmark", shortcut: "⌘W", when: !tabs.tabs.isEmpty) {
            tabs.closeGalleryOrSelected()
        }
        add("help", "Ajuda do Buvard", symbol: "questionmark.circle", shortcut: "⌘?") { tabs.requestTutorial() }
        add("welcome", "Boas-vindas ao Buvard", symbol: "hand.wave") {
            WelcomeRequests.shared.request()
            tabs.showWindow()
        }
        return result
    }
}
