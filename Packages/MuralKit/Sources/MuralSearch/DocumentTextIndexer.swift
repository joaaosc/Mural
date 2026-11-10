import Foundation

/// Põe o texto dos PDFs e EPUBs no índice, um arquivo por vez e em segundo plano: lê do cache em disco quando o arquivo não
/// mudou e, senão, extrai (`DocumentTextExtractor`) e grava o cache. Quem manda trabalho é `enqueue`; mandar de novo o mesmo
/// arquivo é barato (confere o carimbo e o que o índice já tem e segue em frente).
public actor DocumentTextIndexer {
    public struct Job: Equatable, Sendable {
        public var id: SearchDocument.ID
        public var fileURL: URL
        /// O nome em `Items/`: chave do cache.
        public var fileName: String
        public var kind: DocumentText.Kind

        public init(id: SearchDocument.ID, fileURL: URL, fileName: String, kind: DocumentText.Kind) {
            self.id = id
            self.fileURL = fileURL
            self.fileName = fileName
            self.kind = kind
        }
    }

    private let index: SearchIndex
    private let cache: DocumentTextCache?
    private let limits: DocumentTextExtractor.Limits
    private let didIndex: @Sendable () async -> Void
    private var queue: [Job] = []
    private var worker: Task<Void, Never>?

    /// - Parameters:
    ///   - cache: `nil` desliga o cache (o texto só vive no índice).
    ///   - didIndex: chamado depois de cada documento posto no índice, para a tela refazer a consulta em andamento.
    public init(
        index: SearchIndex, cache: DocumentTextCache?, limits: DocumentTextExtractor.Limits = .standard,
        didIndex: @escaping @Sendable () async -> Void = {}
    ) {
        self.index = index
        self.cache = cache
        self.limits = limits
        self.didIndex = didIndex
    }

    public func enqueue(_ jobs: [Job]) {
        for job in jobs {
            // O mesmo cartão duas vezes na fila: vale o pedido mais novo.
            queue.removeAll { $0.id == job.id }
            queue.append(job)
        }
        guard worker == nil, !queue.isEmpty else { return }
        worker = Task(priority: .utility) { [weak self] in await self?.drain() }
    }

    /// Esvazia a fila e cancela o arquivo em andamento (a extração confere o cancelamento a cada página).
    public func cancel() {
        queue.removeAll()
        worker?.cancel()
    }

    /// Apaga do cache em disco o texto de quem não está em `fileNames` (ver `DocumentTextCache.prune`). Roda aqui, fora do
    /// ator principal, porque percorre a pasta do cache.
    public func prune(keeping fileNames: Set<String>) {
        cache?.prune(keeping: fileNames)
    }

    /// Espera a fila esvaziar. Só os testes precisam disto.
    public func waitUntilIdle() async {
        while let current = worker { await current.value }
    }

    private func drain() async {
        while !Task.isCancelled {
            guard !queue.isEmpty else { break }
            let job = queue.removeFirst()
            await process(job)
        }
        worker = nil
        // Pedido que chegou durante o último arquivo de uma tarefa cancelada não pode ficar sem ninguém para atendê-lo.
        if !queue.isEmpty { worker = Task(priority: .utility) { [weak self] in await self?.drain() } }
    }

    private func process(_ job: Job) async {
        guard DocumentTextCache.isPlainFileName(job.fileName), let stamp = DocumentTextCache.stamp(of: job.fileURL) else { return }
        let source = "\(job.fileName)|\(stamp.size)|\(stamp.modified)"
        if await index.documentTextSource(for: job.id) == source { return }
        guard let prepared = try? await Self.prepare(job, stamp: stamp, source: source, cache: cache, limits: limits) else {
            return
        }
        // O cartão pode ter saído do mural durante a extração: então o índice recusa e nada muda.
        if await index.setDocumentText(prepared, for: job.id) { await didIndex() }
    }

    /// Cache ou extração, e a normalização para a busca: tudo fora do ator, porque custa de dezenas de milissegundos a segundos.
    @concurrent
    private static func prepare(
        _ job: Job, stamp: DocumentTextCache.Stamp, source: String, cache: DocumentTextCache?,
        limits: DocumentTextExtractor.Limits
    ) async throws -> IndexedDocumentText {
        if let cached = cache?.load(fileName: job.fileName, stamp: stamp) {
            return IndexedDocumentText(cached, source: source)
        }
        let text = try DocumentTextExtractor.extract(from: job.fileURL, kind: job.kind, limits: limits)
        try Task.checkCancellation()
        // Corte por tempo não vai para o cache: a próxima abertura refaz e pode ler o livro inteiro.
        if !text.wasCutByTime { cache?.store(text, fileName: job.fileName, stamp: stamp) }
        return IndexedDocumentText(text, source: source)
    }
}
