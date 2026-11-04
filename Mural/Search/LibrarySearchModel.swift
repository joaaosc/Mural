import Foundation
import MuralKit
import MuralSearch
import Observation

/// A busca de conteúdo em todos os murais da biblioteca.
///
/// O índice (`SearchIndex`) vive em memória e é construído sob demanda, só quando a pessoa entra no modo Buscar da barra
/// lateral. Depois disso ele é incremental: cada passada de `refresh` relê apenas os murais cuja marca (revisão do conteúdo e
/// nome) mudou e tira os que saíram da lista.
@MainActor
@Observable
final class LibrarySearchModel {
    enum Phase: Equatable {
        case idle
        case indexing(done: Int, total: Int)
        case ready
    }

    /// O que o índice tem de cada mural. Renomear não sobe `contentRevision`, então o nome entra na marca.
    private struct Mark: Equatable {
        var contentRevision: Int
        var name: String
    }

    /// Um cartão que a pasta aberta deve trazer para o meio da janela. Quem rola é a `CollectionView`, que conhece a grade; ela
    /// consome o pedido (`consumeReveal`), e um pedido que ninguém atendeu some sozinho (`open`).
    struct PendingReveal: Equatable {
        let id: UInt64
        let boardID: BoardID
        let itemID: UUID
    }

    /// `nil` quando a consulta está vazia (a tela mostra o painel de etiquetas).
    private(set) var results: SearchResults?
    private(set) var tags: [TagSummary] = []
    private(set) var phase: Phase = .idle
    private(set) var pendingReveal: PendingReveal?

    /// O texto digitado; a busca roda 150 ms depois da última tecla, para não varrer o índice a cada letra.
    var query = "" {
        didSet { scheduleSearch() }
    }

    @ObservationIgnored private let library: BoardLibrary
    @ObservationIgnored private let index = SearchIndex()
    @ObservationIgnored private var marks: [BoardID: Mark] = [:]
    @ObservationIgnored private var routes: [BoardID: BoardRoute] = [:]
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var revealTask: Task<Void, Never>?
    @ObservationIgnored private var revealCount: UInt64 = 0

    init(library: BoardLibrary) {
        self.library = library
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await self?.runSearch()
        }
    }

    private func runSearch() async {
        let parsed = SearchQuery(parsing: query)
        if parsed.isEmpty {
            results = nil
            return
        }
        let found = await index.search(parsed)
        // A consulta pode ter mudado durante a espera pelo ator do índice: o resultado velho não vale.
        guard !Task.isCancelled else { return }
        results = found
    }

    /// Põe o índice em dia com a lista de murais. Uma só atualização fica viva: a nova cancela a anterior e espera por ela
    /// terminar, para duas passadas nunca mexerem nas marcas ao mesmo tempo.
    func refresh(entries: [BoardLibraryEntry], tabs: MuralTabs) async {
        let previous = refreshTask
        previous?.cancel()
        let task = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.performRefresh(entries: entries, tabs: tabs)
        }
        refreshTask = task
        await task.value
    }

    private func performRefresh(entries: [BoardLibraryEntry], tabs: MuralTabs) async {
        let alive = Set(entries.map(\.manifest.id))
        for boardID in marks.keys where !alive.contains(boardID) {
            await index.remove(boardID: boardID)
            marks[boardID] = nil
            routes[boardID] = nil
        }

        let stale = entries.filter { entry in
            marks[entry.manifest.id] != Mark(contentRevision: entry.manifest.contentRevision, name: entry.manifest.name)
        }
        for (position, entry) in stale.enumerated() {
            if Task.isCancelled { return }
            phase = .indexing(done: position, total: stale.count)
            let boardID = entry.manifest.id
            // O modelo vivo da aba tem mudanças que ainda não foram para o disco; os outros murais vêm do pacote.
            let board: Board?
            if let live = tabs.tab(for: boardID)?.session.model?.board {
                board = live
            } else {
                board = try? await library.readBoard(entry.route)
            }
            routes[boardID] = entry.route
            guard let board else { continue }
            await index.replace(
                boardID: boardID, board: board, name: entry.manifest.name, updatedAt: entry.manifest.updatedAt)
            marks[boardID] = Mark(contentRevision: entry.manifest.contentRevision, name: entry.manifest.name)
            // Leitura e gravação passam pelo mesmo ator do repositório: cede a vez entre um mural e outro.
            await Task.yield()
        }
        if Task.isCancelled { return }

        tags = await index.tagSummary()
        phase = .ready
        if !SearchQuery(parsing: query).isEmpty { await runSearch() }
    }

    /// Abre o mural do resultado e leva a tela até ele: o nível do cartão aberto, o cartão marcado e no meio da janela.
    ///
    /// A revelação espera o canvas ficar pronto: até a restauração da posição gravada terminar, a sessão ignora `setNavigation`
    /// (num mural recém-aberto, ou numa aba que volta para a frente, isso leva alguns quadros). Um clique novo cancela a espera
    /// do anterior.
    func open(_ hit: SearchHit, tabs: MuralTabs) {
        // `open` só devolve `nil` para uma rota sem mural.
        guard let route = routes[hit.document.boardID], let tab = tabs.open(route) else { return }
        tabs.focusBoard()
        revealTask?.cancel()
        let document = hit.document
        let session = tab.session
        revealTask = Task { [weak self] in
            guard await session.waitUntilReady(timeout: SearchReveal.readinessTimeout), !Task.isCancelled else { return }
            let inFolder = session.reveal(document)
            guard inFolder, case .item(_, let itemID) = document.id, let self else { return }
            self.revealCount &+= 1
            let reveal = PendingReveal(id: self.revealCount, boardID: document.boardID, itemID: itemID)
            self.pendingReveal = reveal
            // Um pedido que nenhuma pasta atendeu não pode rolar uma pasta aberta mais tarde. O prazo passa dos 1,5 s que a pasta
            // leva, no pior caso, para restaurar a posição de leitura antes de atender; um clique novo o encerra na hora.
            try? await Task.sleep(for: .seconds(3))
            self.consumeReveal(reveal.id)
        }
    }

    /// A pasta atendeu o pedido (ou ele venceu). Só limpa se ainda for o mesmo, para não apagar um mais novo.
    func consumeReveal(_ id: UInt64) {
        if pendingReveal?.id == id { pendingReveal = nil }
    }
}
