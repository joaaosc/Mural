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

    private let imageCache: ImageTextCache?
    private var extractor: ImageTextExtractor?
    private let preferredLanguage: String?
    private let sleep: @Sendable (Duration) async throws -> Void
    private var imageQueue: [SearchIndex.ImageRequest] = []
    private var imageWorker: Task<Void, Never>?
    private var imageKeys: [SearchDocument.ID: (stamp: ImageTextExtractor.Stamp, key: ImageTextCache.Key)] = [:]
    private var inventory: Set<SearchDocument.ID>?
    private var inventoryGeneration = 0
    private var paused = false
    private var recognitionCount = 0
    private var delay: Duration?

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
        imageCache: ImageTextCache? = nil, extractor: ImageTextExtractor? = nil, preferredLanguage: String? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        didIndex: @escaping @Sendable () async -> Void = {}
    ) {
        self.imageCache = imageCache
        self.extractor = extractor
        self.preferredLanguage = preferredLanguage
        self.sleep = sleep
        self.index = index
        self.cache = cache
        self.limits = limits
        self.didIndex = didIndex
    }

    public func enqueue(_ jobs: [Job]) async {
        for job in jobs where job.kind != .image {
            // O mesmo cartão duas vezes na fila: vale o pedido mais novo.
            queue.removeAll { $0.id == job.id }
            queue.append(job)
        }
        if worker == nil, !queue.isEmpty {
            worker = Task(priority: .utility) { [weak self] in await self?.drain() }
        }
        let images = jobs.filter { $0.kind == .image }
        if !images.isEmpty { await updateImages(images, complete: false) }
    }

    /// A lista completa permite podar órfãos só depois de conhecer a chave de cada cópia viva.
    public func updateImages(_ jobs: [Job], complete: Bool) async {
        inventoryGeneration &+= 1
        let generation = inventoryGeneration
        inventory = nil
        var seen = Set<SearchDocument.ID>()
        let requests = jobs.compactMap { job -> SearchIndex.ImageRequest? in
            guard job.kind == .image, seen.insert(job.id).inserted else { return nil }
            let stamp = ImageTextExtractor.stamp(fileURL: job.fileURL, fileName: job.fileName)
            if imageKeys[job.id]?.stamp != stamp { imageKeys[job.id] = nil }
            return SearchIndex.ImageRequest(job: job, stamp: stamp)
        }
        let pending = await index.registerImages(requests)
        guard !Task.isCancelled, generation == inventoryGeneration else { return }
        if complete {
            imageKeys = imageKeys.filter { seen.contains($0.key) }
            // O arquivo que falta ou não se lê nunca terá chave: contado aqui, seguraria a limpeza para sempre.
            inventory = Set(requests.filter { $0.stamp != nil }.map(\.job.id))
            imageQueue = pending
        } else {
            imageQueue.removeAll { seen.contains($0.job.id) }
            imageQueue += pending
        }
        startImages()
    }

    public func setImagesPaused(_ paused: Bool) {
        self.paused = paused
        startImages()
    }

    private func startImages() {
        guard !paused, imageWorker == nil, !imageQueue.isEmpty || inventory != nil else { return }
        imageWorker = Task(priority: .utility) { [weak self] in await self?.drainImages() }
    }

    private func drainImages() async {
        while !Task.isCancelled, !paused, !imageQueue.isEmpty {
            if let worker {
                await worker.value
                continue
            }
            let request = imageQueue.removeFirst()
            do {
                try await processImage(request)
            } catch {
                // Falha de leitura ou do Vision não é resultado vazio. A próxima passada tenta de novo.
            }
        }
        if !Task.isCancelled, !paused, imageQueue.isEmpty, let ids = inventory {
            inventory = nil
            let keys = ids.compactMap { imageKeys[$0]?.key }
            if keys.count == ids.count { await imageCache?.prune(keeping: Set(keys)) }
        }
        imageWorker = nil
        startImages()
    }

    private func processImage(_ request: SearchIndex.ImageRequest) async throws {
        let job = request.job
        guard await index.needsImage(request) else { return }
        let extractor = self.extractor ?? ImageTextExtractor(preferredLanguage: preferredLanguage)
        self.extractor = extractor
        let source = try await extractor.prepare(fileURL: job.fileURL, fileName: job.fileName)
        guard source.stamp == request.stamp, await index.needsImage(request) else { return }
        // Já aqui, e não só depois de publicar: a imagem que o Vision não lê ou que não cabe na memória também não segura a limpeza.
        imageKeys[job.id] = (source.stamp, source.key)
        if await index.rejectImageIfFull(source: source, request: request) { return }
        let text: DocumentText
        if let cached = await imageCache?.load(source.key) {
            text = cached
        } else {
            if let delay {
                try await sleep(delay)
                self.delay = nil
            }
            while let worker { await worker.value }
            try Task.checkCancellation()
            guard await index.needsImage(request), source.isCurrent() else { return }
            if paused {
                imageQueue.insert(request, at: 0)
                return
            }
            recognitionCount += 1
            delay = recognitionCount.isMultiple(of: 10) ? .milliseconds(2_300) : .milliseconds(300)
            text = try await extractor.recognize(source)
            try Task.checkCancellation()
            guard await index.needsImage(request), source.isCurrent() else { return }
            await imageCache?.store(text, for: source.key)
        }
        try Task.checkCancellation()
        let prepared = IndexedDocumentText(text, source: source.key.value)
        if await index.publishImage(prepared, source: source, request: request) { await didIndex() }
    }

    /// Esvazia a fila e cancela o arquivo em andamento (a extração confere o cancelamento a cada página).
    public func cancel() {
        inventoryGeneration &+= 1
        inventory = nil
        imageQueue.removeAll()
        imageWorker?.cancel()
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
        while let current = worker ?? imageWorker { await current.value }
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
