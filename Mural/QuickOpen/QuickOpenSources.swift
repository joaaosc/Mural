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

    /// O título com que o cartão entra no ⌘K; `nil` sem título: foto e vídeo sem título ficam de fora, para não encher a lista de
    /// linhas iguais ("Foto", "Foto"…). O lugar do Mapas sem nome da pessoa também: o título guardado pode ter vindo do MapKit.
    static func listedTitle(of item: BoardItem) -> String? {
        guard !item.hasUnauthoredMapTitle else { return nil }
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    /// Os cartões do mural da frente, pastas inclusas; o detalhe é a trilha de pastas em que o cartão está.
    private static func cards(in tabs: MuralTabs) -> [QuickOpenItem] {
        guard let tab = tabs.selected, let model = tab.session.model else { return [] }
        let board = model.board
        let boardID = tab.boardID
        let route = tab.route
        let boardName = tab.title
        let trails = folderTrails(in: board)
        return board.items.compactMap { item in
            guard let title = Self.listedTitle(of: item) else { return nil }
            let folders = trails[item.id] ?? ""
            let document = SearchDocument(locating: item.id, kind: item.kind, title: title, in: boardID, boardName: boardName)
            return QuickOpenItem(
                id: "card-\(item.id.uuidString)", kind: .card, title: title, detail: folders.isEmpty ? nil : folders,
                symbol: item.kind.creationSymbol
            ) {
                tabs.search?.open(document, route: route, tabs: tabs)
            }
        }
    }

    /// A trilha de pastas de cada cartão ("Casa › Cozinha"; vazia para o que está solto no mural). Sobe os pais por um dicionário
    /// montado uma vez: `Board.ancestors(of:)` acha cada pai com uma busca linear, e com milhares de cartões isso travava o
    /// ator principal ao abrir o painel. Mesma regra de `Board.ancestors(of:)`: só pastas, e para num pai ausente ou repetido.
    static func folderTrails(in board: Board) -> [UUID: String] {
        let byID = Dictionary(board.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var trails: [UUID: String] = [:]
        trails.reserveCapacity(board.items.count)
        for item in board.items where trails[item.id] == nil {
            var titles: [String] = []
            var visited: Set<UUID> = [item.id]
            var next = byID[item.id]?.parentID
            while let parentID = next, let parent = byID[parentID], parent.kind == .folder, visited.insert(parentID).inserted {
                titles.append(parent.title)
                next = parent.parentID
            }
            trails[item.id] = titles.reversed().joined(separator: " › ")
        }
        return trails
    }
}
