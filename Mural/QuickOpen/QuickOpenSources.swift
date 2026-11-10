import Foundation
import MuralKit
import MuralSearch

extension MuralTabs {
    /// Abrir Rápido (⌘K): lista os murais, os comandos e os cartões do mural da frente, e põe o painel na tela. Os cartões vêm
    /// do modelo vivo da aba, então incluem o que ainda não foi gravado.
    func presentQuickOpen() {
        quickOpen.onClose = { [weak self] in self?.focusBoard() }
        quickOpen.present(QuickOpenSources.items(for: self))
    }
}

/// De onde vêm as linhas do Abrir Rápido. Cada fonte devolve só o que está disponível agora: comando que o menu deixaria
/// apagado nem aparece.
enum QuickOpenSources {
    static func items(for tabs: MuralTabs) -> [QuickOpenItem] {
        boards(in: tabs) + QuickOpenCommands.items(for: tabs) + cards(in: tabs)
    }

    /// Os murais da biblioteca, do mexido há menos tempo ao mais antigo.
    private static func boards(in tabs: MuralTabs) -> [QuickOpenItem] {
        tabs.sidebarLibrary.entries.sorted { $0.manifest.updatedAt > $1.manifest.updatedAt }.map { entry in
            QuickOpenItem(
                id: "board-\(entry.manifest.id.rawValue.uuidString)", kind: .board, title: entry.manifest.name,
                symbol: "rectangle.on.rectangle"
            ) {
                tabs.open(entry.route, title: entry.manifest.name)
                tabs.focusBoard()
            }
        }
    }

    /// Os cartões do mural da frente, pastas inclusas; o detalhe é a trilha de pastas em que o cartão está.
    private static func cards(in tabs: MuralTabs) -> [QuickOpenItem] {
        guard let tab = tabs.selected, let model = tab.session.model else { return [] }
        let board = model.board
        let boardID = tab.boardID
        let route = tab.route
        let boardName = tab.title
        return board.items.compactMap { item in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let folders = board.ancestors(of: item.id).reversed().map(\.title).joined(separator: " › ")
            let document = SearchDocument(locating: item.id, kind: item.kind, title: title, in: boardID, boardName: boardName)
            return QuickOpenItem(
                id: "card-\(item.id.uuidString)", kind: .card, title: title, detail: folders.isEmpty ? nil : folders,
                symbol: item.kind.creationSymbol
            ) {
                tabs.search?.open(document, route: route, tabs: tabs)
            }
        }
    }
}
