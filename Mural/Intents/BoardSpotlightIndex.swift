import AppIntents
import CoreSpotlight
import MuralKit
import Observation
import os

@MainActor
final class BoardSpotlightIndex {
    private let tabs: MuralTabs
    private let query: BoardEntityQuery
    private let replace: @Sendable ([BoardEntity]) async throws -> Void
    private var refreshTask: Task<Void, Never>?
    private let settle: Duration
    private var needsRefresh = false
    private var lastIndexed: [BoardEntity]?

    init(
        tabs: MuralTabs,
        settle: Duration = .seconds(3),
        replace: @escaping @Sendable ([BoardEntity]) async throws -> Void = replaceEntities
    ) {
        self.tabs = tabs
        self.settle = settle
        query = BoardEntityQuery(library: tabs.registry.library)
        self.replace = replace
    }

    static func install(tabs: MuralTabs) -> BoardSpotlightIndex? {
        guard !WelcomePolicy.isRunningTests && !LaunchConfiguration.isUITesting else { return nil }
        AppDependencyManager.shared.add(dependency: tabs.registry.library)
        AppDependencyManager.shared.add(dependency: tabs)
        let index = BoardSpotlightIndex(tabs: tabs)
        index.start()
        return index
    }

    func start() {
        observeLibrary()
        Task { await refresh() }
    }

    private func observeLibrary() {
        withObservationTracking {
            _ = tabs.libraryRevision
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.observeLibrary()
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        needsRefresh = true
        if refreshTask == nil {
            refreshTask = Task {
                repeat {
                    // Cada gravação automática sobe `libraryRevision`: esperar antes de ler junta as seguintes numa leitura só.
                    do { try await Task.sleep(for: settle) } catch { break }
                    needsRefresh = false
                    do {
                        let query = query
                        let replace = replace
                        let previous = lastIndexed
                        lastIndexed = try await Task.detached(priority: .utility) {
                            let entities = try await query.suggestedEntities()
                            if entities != previous { try await replace(entities) }
                            return entities
                        }.value
                    } catch {
                        lastIndexed = nil
                        Logger(subsystem: "com.joaocosta.Mural", category: "Spotlight")
                            .error("Não foi possível atualizar os murais no Spotlight: \(error, privacy: .private)")
                    }
                } while needsRefresh
                refreshTask = nil
            }
        }
        await refreshTask?.value
    }

    nonisolated private static func replaceEntities(_ entities: [BoardEntity]) async throws {
        let index = CSSearchableIndex(name: "Buvard.Library")
        // shortcut: falhar após apagar deixa o índice vazio até a próxima atualização; rever se a falha se repetir.
        try await index.deleteAppEntities(ofType: BoardEntity.self)
        try await index.indexAppEntities(entities)
        // As frases com o nome do mural ("Abrir Viagem no Buvard") só passam a valer depois de o sistema reler os parâmetros.
        BuvardShortcuts.updateAppShortcutParameters()
    }
}
