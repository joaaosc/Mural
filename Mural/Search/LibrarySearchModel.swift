import AppKit
import Foundation
import MuralKit
import MuralSearch
import Observation

/// A busca de conteúdo em todos os murais da biblioteca.
///
/// O índice (`SearchIndex`) vive em memória e é construído sob demanda, só quando o campo de busca da barra lateral ganha o
/// foco (`prepareIndex`). Depois disso ele é incremental: cada passada de `refresh` relê apenas os murais cuja marca (revisão do conteúdo e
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

    /// O PDF que a busca de conteúdo abriu e onde ligar a busca interna dele: a página do achado e o termo. Quem atende é a página
    /// do PDF (`PDFDetailView`), que o consome (`consumePDFSearch`); um pedido que ninguém atendeu some sozinho.
    struct PendingPDFSearch: Equatable {
        let id: UInt64
        let itemID: UUID
        let pageIndex: Int
        let term: String
    }

    /// A nota que a busca de conteúdo abriu e o termo para a busca interna dela. Quem atende é a página da nota (`TextDetailView`),
    /// que o consome (`consumeNoteSearch`); um pedido que ninguém atendeu some sozinho.
    struct PendingNoteSearch: Equatable {
        let id: UInt64
        let itemID: UUID
        let term: String
    }

    /// `nil` quando a consulta está vazia (a tela mostra o painel de etiquetas).
    private(set) var results: SearchResults?
    /// Todos os murais com resultado, sem o corte de 200 resultados de `results` (a galeria usa este).
    private(set) var resultBoardIDs: Set<BoardID>?
    private(set) var tags: [TagSummary] = []
    private(set) var phase: Phase = .idle
    private(set) var pendingReveal: PendingReveal?
    private(set) var pendingPDFSearch: PendingPDFSearch?
    private(set) var pendingNoteSearch: PendingNoteSearch?

    /// O texto digitado; a busca roda 150 ms depois da última tecla, para não varrer o índice a cada letra.
    var query = "" {
        didSet { scheduleSearch() }
    }

    /// As fichas escolhidas; combinam com o texto e entre si (E).
    private(set) var tokens: [SearchToken] = [] {
        didSet { scheduleSearch() }
    }

    /// `true` depois que o campo ganhou o foco ao menos uma vez: só a partir daí o índice é construído e mantido em dia.
    private(set) var hasStartedIndexing = false

    /// A consulta que vai para o interpretador: os operadores das fichas seguidos do texto.
    var composedQuery: String {
        (tokens.map(\.operatorText) + [query]).joined(separator: " ")
    }

    /// Há algo a buscar (texto ou ficha que a consulta entenda). Com `false`, a barra mostra a lista de murais ou as sugestões.
    var isActive: Bool { !SearchQuery(parsing: composedQuery).isEmpty }

    /// O mural a que a busca está restrita (ficha "Neste mural"), se houver.
    var scopeBoardID: BoardID? { tokens.lazy.compactMap(\.scopeBoardID).first }

    /// Restringe a busca a um mural; chamar de novo com o mesmo mural não desliga (ao contrário de `toggle`).
    func scope(to boardID: BoardID) {
        tokens = tokens.filter { $0.kind != .scope } + [.scope(boardID)]
    }

    /// Liga ou desliga uma ficha. Tipo e cor valem um por vez (um cartão só tem um de cada), então a nova troca a anterior; as
    /// etiquetas se acumulam.
    func toggle(_ token: SearchToken) {
        if let existing = tokens.firstIndex(of: token) {
            tokens.remove(at: existing)
            return
        }
        var next = tokens
        if token.kind != .tag { next.removeAll { $0.kind == token.kind } }
        next.append(token)
        tokens = next
    }

    func remove(_ token: SearchToken) {
        tokens.removeAll { $0 == token }
    }

    /// Esc no campo: limpa o texto e as fichas, e o resultado some na hora (sem esperar a pausa de 150 ms).
    func clear() {
        query = ""
        tokens = []
        searchTask?.cancel()
        results = nil
        resultBoardIDs = nil
    }

    @ObservationIgnored let library: BoardLibrary
    @ObservationIgnored private let index = SearchIndex()
    @ObservationIgnored private var marks: [BoardID: Mark] = [:]
    @ObservationIgnored private var routes: [BoardID: BoardRoute] = [:]
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var revealTask: Task<Void, Never>?
    @ObservationIgnored private var revealCount: UInt64 = 0
    /// Os nomes dos arquivos de PDF e EPUB de cada mural indexado: a lista COMPLETA dos que existem, para o cache de texto em
    /// disco apagar o de quem saiu (`DocumentTextIndexer.prune`).
    @ObservationIgnored private var documentFileNames: [BoardID: Set<String>] = [:]
    @ObservationIgnored private var imageJobs: [BoardID: [DocumentTextIndexer.Job]] = [:]
    @ObservationIgnored private let imageCache: ImageTextCache?
    @ObservationIgnored private let imageExtractor: ImageTextExtractor?
    @ObservationIgnored private var pressure: (any DispatchSourceMemoryPressure)?
    @ObservationIgnored private var lowMemory = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var progressTask: Task<Void, Never>?
    @ObservationIgnored private let documentCache: DocumentTextCache?
    /// Extrai, em segundo plano e um arquivo por vez, o texto dos PDFs e EPUBs e o põe no índice. Preguiçoso porque o aviso de
    /// "mais um documento indexado" precisa de `self`.
    @ObservationIgnored private(set) lazy var documentIndexer = DocumentTextIndexer(
        index: index, cache: documentCache, imageCache: imageCache, extractor: imageExtractor,
        preferredLanguage: Bundle.main.preferredLocalizations.first, didIndex: { [weak self] in await self?.documentTextDidChange() })

    isolated deinit {
        pressure?.cancel()
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        progressTask?.cancel()
        if hasStartedIndexing {
            let indexer = documentIndexer
            Task { await indexer.cancel() }
        }
        searchTask?.cancel()
        refreshTask?.cancel()
        revealTask?.cancel()
    }

    init(
        library: BoardLibrary, documentCache: DocumentTextCache? = .standard, imageCache: ImageTextCache? = .standard,
        imageExtractor: ImageTextExtractor? = nil
    ) {
        self.imageCache = imageCache
        self.imageExtractor = imageExtractor
        self.library = library
        self.documentCache = documentCache
    }

    /// Mais um documento ganhou texto no índice: a consulta em andamento pode ter novos resultados. Refazê-la passa pela mesma
    /// pausa de 150 ms da digitação, então uma rajada de documentos (cache lido de uma vez) vira uma busca só.
    private func documentTextDidChange() {
        guard isActive, progressTask == nil else { return }
        progressTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            self?.progressTask = nil
            await self?.runSearch()
        }
    }

    private func scheduleSearch() {
        progressTask?.cancel()
        progressTask = nil
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard !Task.isCancelled else { return }
            await self?.runSearch()
        }
    }

    private func runSearch() async {
        let input = composedQuery
        let parsed = SearchQuery(parsing: input)
        if parsed.isEmpty {
            results = nil
            resultBoardIDs = nil
            return
        }
        let scope = scopeBoardID
        let found = await index.search(parsed, in: scope)
        let boards = await index.boardIDs(matching: parsed, in: scope)
        // A consulta pode ter mudado durante a espera pelo ator do índice: o resultado velho não vale.
        guard !Task.isCancelled, input == composedQuery, scope == scopeBoardID else { return }
        results = found
        resultBoardIDs = boards
    }

    private var pauseImages: Bool {
        lowMemory || !NSApp.isActive || ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
    }

    static func isLowMemory(_ events: DispatchSource.MemoryPressureEvent) -> Bool {
        events.contains(.warning) || events.contains(.critical)
    }

    private func observeImageAvailability() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.lowMemory = Self.isLowMemory(self.pressure?.data ?? [])
                self.updateImageAvailability()
            }
        }
        pressure = source
        source.resume()
        for name in [
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
            ProcessInfo.thermalStateDidChangeNotification,
        ] {
            observers.append(
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.updateImageAvailability() }
                })
        }
    }

    private func updateImageAvailability() {
        Task { [weak self] in
            guard let self else { return }
            await documentIndexer.setImagesPaused(pauseImages)
        }
    }

    /// O campo ganhou o foco: marca o índice como pedido e o constrói. Chamar de novo só o põe em dia.
    func prepareIndex(entries: [BoardLibraryEntry], tabs: MuralTabs) async {
        if !hasStartedIndexing, imageExtractor == nil { observeImageAvailability() }
        hasStartedIndexing = true
        await refresh(entries: entries, tabs: tabs)
    }

    /// A biblioteca mudou: mantém o índice em dia, mas só se a pessoa já o pediu (o app não indexa sem que a busca seja usada).
    func refreshIfStarted(entries: [BoardLibraryEntry], tabs: MuralTabs) async {
        guard hasStartedIndexing else { return }
        await refresh(entries: entries, tabs: tabs)
    }

    /// As sugestões que ainda não viraram ficha: com a busca em andamento, a lista de sugestões mostra só o que falta somar.
    func unselected(_ suggestions: [SearchToken]) -> [SearchToken] {
        suggestions.filter { !tokens.contains($0) }
    }

    /// Os murais da lista cujo nome bate com o texto digitado, do atualizado há menos tempo ao mais antigo. Vale na hora, sem o
    /// índice: é a busca rápida por nome. Com fichas, o nome sozinho não responde ao filtro, então não há acerto por nome.
    func nameMatches(in entries: [BoardLibraryEntry]) -> [BoardLibraryEntry] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard tokens.isEmpty, !text.isEmpty else { return [] }
        return entries.filter { $0.manifest.name.localizedStandardContains(text) }
            .sorted { $0.manifest.updatedAt > $1.manifest.updatedAt }
    }

    /// Os murais que a galeria mostra com a busca ativa: os que têm algum resultado (nome ou conteúdo). Enquanto o índice não
    /// responde, vale o nome contra o texto digitado. `nil` quando não há busca (ou só há fichas e o índice ainda não está
    /// pronto), e então a galeria não filtra.
    func matchingBoardIDs(in entries: [BoardLibraryEntry]) -> Set<BoardID>? {
        guard isActive else { return nil }
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var ids = Set<BoardID>()
        if !text.isEmpty {
            ids.formUnion(entries.filter { $0.manifest.name.localizedStandardContains(text) }.map(\.manifest.id))
        }
        if let scope = scopeBoardID { ids.formIntersection([scope]) }
        if let resultBoardIDs {
            ids.formUnion(resultBoardIDs)
        } else if text.isEmpty {
            return nil
        }
        return ids
    }

    /// Põe o índice em dia com a lista de murais. Uma só atualização fica viva: a nova cancela a anterior e espera por ela
    /// terminar, para duas passadas nunca mexerem nas marcas ao mesmo tempo.
    func refresh(entries: [BoardLibraryEntry], tabs: MuralTabs) async {
        let sidebar = tabs.sidebarLibrary
        let complete = sidebar.isLoaded && sidebar.error == nil && sidebar.unreadable.isEmpty
        let previous = refreshTask
        previous?.cancel()
        let task = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            await self?.performRefresh(entries: entries, tabs: tabs, complete: complete)
        }
        refreshTask = task
        await task.value
    }

    private func performRefresh(entries: [BoardLibraryEntry], tabs: MuralTabs, complete: Bool) async {
        let alive = Set(entries.map(\.manifest.id))
        for boardID in routes.keys where !alive.contains(boardID) {
            await index.remove(boardID: boardID)
            marks[boardID] = nil
            routes[boardID] = nil
            documentFileNames[boardID] = nil
            imageJobs[boardID] = nil
        }

        let stale = entries.filter { entry in
            marks[entry.manifest.id] != Mark(contentRevision: entry.manifest.contentRevision, name: entry.manifest.name)
        }
        var readEveryBoard = complete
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
            guard let board else {
                readEveryBoard = false
                continue
            }
            await index.replace(
                boardID: boardID, board: board, name: entry.manifest.name, updatedAt: entry.manifest.updatedAt)
            guard let documents = await documentJobs(for: board, boardID: boardID, route: entry.route) else {
                // Sem a pasta do mural a lista de arquivos dele é desconhecida: sem poda nesta passada, e sem marca, para a
                // próxima tentar de novo.
                readEveryBoard = false
                continue
            }
            let books = documents.filter { $0.kind != .image }
            imageJobs[boardID] = documents.filter { $0.kind == .image }
            documentFileNames[boardID] = Set(books.map(\.fileName))
            await documentIndexer.enqueue(books)
            marks[boardID] = Mark(contentRevision: entry.manifest.contentRevision, name: entry.manifest.name)
            // Leitura e gravação passam pelo mesmo ator do repositório: cede a vez entre um mural e outro.
            await Task.yield()
        }
        if Task.isCancelled { return }

        // Só com todos os murais lidos a lista de arquivos vivos está completa; senão apagaria cache de documento que existe.
        if readEveryBoard { await documentIndexer.prune(keeping: documentFileNames.values.reduce(into: []) { $0.formUnion($1) }) }
        if hasStartedIndexing {
            let focused = tabs.selected?.boardID
            let jobs = entries.flatMap { imageJobs[$0.manifest.id] ?? [] }
            let ordered = jobs.filter { $0.id.boardID == focused } + jobs.filter { $0.id.boardID != focused }
            if imageExtractor == nil { await documentIndexer.setImagesPaused(pauseImages) }
            await documentIndexer.updateImages(ordered, complete: readEveryBoard)
        }
        tags = await index.tagSummary()
        phase = .ready
        if isActive { await runSearch() }
    }

    /// Abre o mural do resultado e leva a tela até ele: o nível do cartão aberto, o cartão marcado e no meio da janela.
    ///
    /// A revelação espera o canvas ficar pronto: até a restauração da posição gravada terminar, a sessão ignora `setNavigation`
    /// (num mural recém-aberto, ou numa aba que volta para a frente, isso leva alguns quadros). Um clique novo cancela a espera
    /// do anterior.
    func open(_ hit: SearchHit, tabs: MuralTabs) {
        guard let route = routes[hit.document.boardID] else { return }
        open(hit.document, route: route, tabs: tabs, pdfSearch: Self.pdfSearch(for: hit), noteSearch: Self.noteSearch(for: hit))
    }

    /// O termo para a busca interna da nota, quando o resultado veio do texto dela. É o trecho achado como está no texto (a busca
    /// da nota ignora maiúsculas e acentos). Achado só no título, na etiqueta ou em outro campo não leva a busca para a página.
    static func noteSearch(for hit: SearchHit) -> String? {
        guard hit.field == .text, hit.document.kind == .card(.text), let snippet = hit.snippet,
            let first = snippet.matches.first
        else { return nil }
        let term = String(snippet.text[first]).trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? nil : term
    }

    /// A página e o termo para a busca interna do PDF, quando o resultado veio do texto de um PDF. O termo é o trecho achado como
    /// está no texto do documento (a busca do PDF ignora maiúsculas e acentos).
    private static func pdfSearch(for hit: SearchHit) -> (pageIndex: Int, term: String)? {
        guard hit.field == .documentText, let location = hit.location, location.kind == .pdf, let snippet = hit.snippet,
            let first = snippet.matches.first
        else { return nil }
        return (location.index, String(snippet.text[first]))
    }

    /// O mesmo caminho do clique num resultado, para quem já sabe a rota do mural (o Abrir Rápido).
    func open(
        _ document: SearchDocument, route: BoardRoute, tabs: MuralTabs, pdfSearch: (pageIndex: Int, term: String)? = nil,
        noteSearch: String? = nil
    ) {
        // `open` só devolve `nil` para uma rota sem mural.
        guard let tab = tabs.open(route) else { return }
        tabs.focusBoard()
        revealTask?.cancel()
        let session = tab.session
        revealTask = Task { [weak self] in
            guard await session.waitUntilReady(timeout: SearchReveal.readinessTimeout), !Task.isCancelled else { return }
            let inFolder = session.reveal(document)
            if let pdfSearch, case .item(_, let itemID) = document.id, let model = session.model, let self {
                // Abre a página do PDF e deixa o pedido: a busca interna só roda depois de o documento abrir.
                session.setNavigation(path: SearchReveal.path(to: itemID, in: model.board) + [.item(itemID)], filter: nil)
                self.revealCount &+= 1
                let request = PendingPDFSearch(
                    id: self.revealCount, itemID: itemID, pageIndex: pdfSearch.pageIndex, term: pdfSearch.term)
                self.pendingPDFSearch = request
                defer { self.consumePDFSearch(request.id) }
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                return
            }
            if let noteSearch, case .item(_, let itemID) = document.id, let model = session.model, let self {
                // Abre a página da nota e deixa o pedido: a busca interna só roda depois de a nota entrar na página.
                session.setNavigation(path: SearchReveal.path(to: itemID, in: model.board) + [.item(itemID)], filter: nil)
                self.revealCount &+= 1
                let request = PendingNoteSearch(id: self.revealCount, itemID: itemID, term: noteSearch)
                self.pendingNoteSearch = request
                defer { self.consumeNoteSearch(request.id) }
                do { try await Task.sleep(for: .seconds(20)) } catch { return }
                return
            }
            guard inFolder, case .item(_, let itemID) = document.id, let self else { return }
            self.revealCount &+= 1
            let reveal = PendingReveal(id: self.revealCount, boardID: document.boardID, itemID: itemID)
            self.pendingReveal = reveal
            // Um pedido que nenhuma pasta atendeu não pode rolar uma pasta aberta mais tarde. O prazo passa dos 1,5 s que a pasta
            // leva, no pior caso, para restaurar a posição de leitura antes de atender; um clique novo o encerra na hora.
            defer { self.consumeReveal(reveal.id) }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    /// A página do PDF atendeu o pedido (ou ele venceu). Só limpa se ainda for o mesmo.
    func consumePDFSearch(_ id: UInt64) {
        if pendingPDFSearch?.id == id { pendingPDFSearch = nil }
    }

    /// A página da nota atendeu o pedido (ou ele venceu). Só limpa se ainda for o mesmo.
    func consumeNoteSearch(_ id: UInt64) {
        if pendingNoteSearch?.id == id { pendingNoteSearch = nil }
    }

    /// A pasta atendeu o pedido (ou ele venceu). Só limpa se ainda for o mesmo, para não apagar um mais novo.
    func consumeReveal(_ id: UInt64) {
        if pendingReveal?.id == id { pendingReveal = nil }
    }
}
