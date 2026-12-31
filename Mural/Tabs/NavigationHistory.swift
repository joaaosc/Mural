import Foundation
import MuralKit
import Observation

/// Uma parada no histórico de navegação da janela (Voltar/Avançar como no Safari): ou a galeria num filtro, ou um mural num
/// nível interno (raiz, pasta ou página de cartão).
enum NavigationLocation: Equatable {
    case gallery(GalleryFilter)
    case board(route: BoardRoute, path: [Destination])

    var boardID: BoardID? {
        guard case .board(let route, _) = self else { return nil }
        switch route {
        case .library: return nil
        case .welcomeDraft(let id), .saved(let id): return id
        }
    }

    func replacingRoute(_ old: BoardRoute, with new: BoardRoute) -> NavigationLocation {
        guard case .board(let route, let path) = self, route == old else { return self }
        return .board(route: new, path: path)
    }
}

/// Pilha de histórico Voltar/Avançar da janela, independente do histórico de edição (`UndoManager`).
///
/// Registrar uma visita nova limpa a pilha de Avançar e evita duplicar paradas idênticas seguidas. Durante o replay de Voltar ou
/// Avançar, novas gravações ficam suspensas para não corromper as pilhas.
@MainActor
@Observable
final class NavigationHistory {
    static let maxEntries = 64

    private(set) var backStack: [NavigationLocation] = []
    private(set) var forwardStack: [NavigationLocation] = []
    private(set) var current: NavigationLocation?
    @ObservationIgnored private var isReplaying = false

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// Registra uma mudança de lugar iniciada pela pessoa.
    func visit(_ location: NavigationLocation) {
        guard !isReplaying, current != location else { return }
        if let previous = current {
            backStack.append(previous)
            if backStack.count > Self.maxEntries {
                backStack.removeFirst(backStack.count - Self.maxEntries)
            }
        }
        current = location
        forwardStack.removeAll()
    }

    /// Define a posição atual sem criar entrada de Voltar (usado ao restaurar abas no arranque).
    func syncCurrent(_ location: NavigationLocation) {
        guard !isReplaying else { return }
        current = location
    }

    /// Executa a aplicação de um destino vindo de Voltar/Avançar sem registrar uma nova visita.
    func performReplay(_ apply: () -> Void) {
        let wasReplaying = isReplaying
        isReplaying = true
        defer { isReplaying = wasReplaying }
        apply()
    }

    /// Recua uma parada e devolve o destino a mostrar.
    func stepBack() -> NavigationLocation? {
        guard let target = backStack.popLast(), let previous = current else { return nil }
        forwardStack.append(previous)
        if forwardStack.count > Self.maxEntries {
            forwardStack.removeFirst(forwardStack.count - Self.maxEntries)
        }
        current = target
        return target
    }

    /// Avança uma parada e devolve o destino a mostrar.
    func stepForward() -> NavigationLocation? {
        guard let target = forwardStack.popLast(), let previous = current else { return nil }
        backStack.append(previous)
        if backStack.count > Self.maxEntries {
            backStack.removeFirst(backStack.count - Self.maxEntries)
        }
        current = target
        return target
    }

    /// Atualiza as paradas quando um rascunho de exemplo é promovido a mural salvo.
    func replaceRoute(_ old: BoardRoute, with new: BoardRoute) {
        backStack = Self.deduplicated(backStack.map { $0.replacingRoute(old, with: new) })
        current = current?.replacingRoute(old, with: new)
        forwardStack = Self.deduplicated(forwardStack.map { $0.replacingRoute(old, with: new) })
    }

    /// Remove paradas de um mural excluído para Voltar/Avançar não tentar reabri-lo.
    func removeBoard(_ boardID: BoardID) {
        backStack = Self.deduplicated(backStack.filter { $0.boardID != boardID })
        forwardStack = Self.deduplicated(forwardStack.filter { $0.boardID != boardID })
        if current?.boardID == boardID {
            current = nil
        }
        while let last = backStack.last, last == current {
            backStack.removeLast()
        }
        while let last = forwardStack.last, last == current {
            forwardStack.removeLast()
        }
    }

    private static func deduplicated(_ entries: [NavigationLocation]) -> [NavigationLocation] {
        var result: [NavigationLocation] = []
        for entry in entries where result.last != entry {
            result.append(entry)
        }
        return result
    }
}
