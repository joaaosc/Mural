import AppKit
import CoreGraphics
import Foundation
import MuralKit

/// Guarda as miniaturas já geradas, com teto em bytes de pixels: passando dele, saem as usadas há mais tempo. Com o app em
/// segundo plano (depois de `backgroundReleaseDelay`) ou com o sistema pedindo memória, o cache inteiro é solto: a miniatura
/// que está na tela continua na tela, porque a `ThumbnailView` guarda a própria imagem; o cache só serve para o cartão que
/// volta a aparecer.
@MainActor
final class ThumbnailCache {
    static let shared: ThumbnailCache = {
        let cache = ThumbnailCache()
        cache.observeSystemSignals()
        return cache
    }()

    typealias Loader = @Sendable (ThumbnailRequest) async -> CGImage?
    typealias RequestObserver = @MainActor (ThumbnailRequest) -> Void

    /// O teto padrão: cerca de 50 miniaturas de 640 px. Antes eram 256 MB, mais que o app inteiro deveria usar parado.
    static let defaultByteLimit = 64 * 1024 * 1024

    private struct InFlight {
        let id: UUID
        let task: Task<CGImage?, Never>
        var waiters: Set<UUID>
    }

    private struct Stored {
        let image: CGImage
        var lastUse: UInt64
    }

    /// Um dicionário próprio, e não `NSCache`: o descarte do `NSCache` não é garantido nem previsível, e o teto precisa valer.
    private var stored: [ThumbnailRequest: Stored] = [:]
    private(set) var storedBytes = 0
    private var useClock: UInt64 = 0
    /// As imagens de uma capa enquanto ela é desenhada (`withPinned`): valem mesmo que o teto já as tenha tirado do cache.
    private var pinned: [ThumbnailRequest: CGImage] = [:]
    private let byteLimit: Int
    private let backgroundReleaseDelay: Duration
    /// A liberação agendada ao sair do primeiro plano; voltar antes do prazo a cancela.
    private(set) var backgroundRelease: Task<Void, Never>?
    private var memoryPressure: (any DispatchSourceMemoryPressure)?
    private var notificationObservers: [any NSObjectProtocol] = []
    private let loader: Loader
    private let requestObserver: RequestObserver?
    private let decodeLimiter: DecodeLimiter
    private var inFlight: [ThumbnailRequest: InFlight] = [:]

    init(
        loader: @escaping Loader = { request in
            await ThumbnailLoader.cgImage(
                for: request.url,
                kind: request.kind,
                maxPixelSize: request.maxPixelSize
            )
        },
        requestObserver: RequestObserver? = nil,
        decodeConcurrency: Int = 4,
        byteLimit: Int = ThumbnailCache.defaultByteLimit,
        backgroundReleaseDelay: Duration = .seconds(30)
    ) {
        self.loader = loader
        self.requestObserver = requestObserver
        self.decodeLimiter = DecodeLimiter(limit: decodeConcurrency)
        self.byteLimit = byteLimit
        self.backgroundReleaseDelay = backgroundReleaseDelay
    }

    isolated deinit {
        for token in notificationObservers { NotificationCenter.default.removeObserver(token) }
        memoryPressure?.cancel()
        backgroundRelease?.cancel()
        for entry in inFlight.values { entry.task.cancel() }
    }

    nonisolated static func byteCount(of image: CGImage) -> Int { image.bytesPerRow * image.height }

    /// Miniatura já pronta, sem esperar: evita o quadro cinza quando um cartão reaparece.
    func cachedImage(for request: ThumbnailRequest) -> CGImage? {
        if let image = pinned[request] { return image }
        guard var entry = stored[request] else { return nil }
        useClock &+= 1
        entry.lastUse = useClock
        stored[request] = entry
        return entry.image
    }

    func image(for request: ThumbnailRequest) async -> CGImage? {
        requestObserver?(request)
        guard !Task.isCancelled else { return nil }
        if let cached = cachedImage(for: request) { return cached }

        let waiterID = UUID()
        let entry: InFlight
        if var existing = inFlight[request] {
            existing.waiters.insert(waiterID)
            inFlight[request] = existing
            entry = existing
        } else {
            let loader = self.loader
            let decodeLimiter = self.decodeLimiter
            let task = Task<CGImage?, Never> {
                guard await decodeLimiter.acquire() else { return nil }
                guard !Task.isCancelled else {
                    await decodeLimiter.release()
                    return nil
                }
                let image = await loader(request)
                await decodeLimiter.release()
                return image
            }
            let newEntry = InFlight(id: UUID(), task: task, waiters: [waiterID])
            inFlight[request] = newEntry
            entry = newEntry
        }

        defer {
            releaseWaiter(waiterID, for: request, entryID: entry.id, cancelIfLast: Task.isCancelled)
        }

        let image = await withTaskCancellationHandler {
            await entry.task.value
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.releaseWaiter(waiterID, for: request, entryID: entry.id, cancelIfLast: true)
            }
        }
        guard !Task.isCancelled, inFlight[request]?.id == entry.id, let image else { return nil }
        store(image, for: request)
        return image
    }

    /// Descarta uma miniatura pronta e impede uma geração antiga do mesmo pedido de repovoar o cache.
    func invalidate(_ request: ThumbnailRequest) {
        remove(request)
        guard let entry = inFlight.removeValue(forKey: request) else { return }
        entry.task.cancel()
    }

    /// Solta todas as miniaturas prontas. As gerações em andamento seguem: quem as pediu ainda está esperando.
    func removeAll() {
        stored.removeAll()
        storedBytes = 0
    }

    /// Desenha com `images` valendo como se estivessem no cache: a capa aquece dezenas de miniaturas antes de desenhar, e o
    /// teto pode já ter tirado as primeiras. O desenho é síncrono, então nada mais lê o cache enquanto elas valem.
    func withPinned<Result>(_ images: [ThumbnailRequest: CGImage], _ body: () -> Result) -> Result {
        pinned = images
        defer { pinned = [:] }
        return body()
    }

    /// O app deixou de ser o ativo: depois de `backgroundReleaseDelay`, solta o cache. Voltar antes cancela.
    func applicationDidResignActive() {
        backgroundRelease?.cancel()
        let delay = backgroundReleaseDelay
        backgroundRelease = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.removeAll()
        }
    }

    func applicationDidBecomeActive() {
        backgroundRelease?.cancel()
        backgroundRelease = nil
    }

    /// Liga o cache compartilhado aos avisos do sistema; as instâncias dos testes chamam os métodos acima direto.
    private func observeSystemSignals() {
        let center = NotificationCenter.default
        notificationObservers.append(
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.applicationDidResignActive() }
            })
        notificationObservers.append(
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.applicationDidBecomeActive() }
            })
        // Com o sistema pedindo memória (aviso ou crítico), solta tudo na hora. A fonte vive tanto quanto o cache.
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.removeAll() }
        }
        source.resume()
        memoryPressure = source
    }

    private func store(_ image: CGImage, for request: ThumbnailRequest) {
        remove(request)
        useClock &+= 1
        stored[request] = Stored(image: image, lastUse: useClock)
        storedBytes += Self.byteCount(of: image)
        guard storedBytes > byteLimit else { return }
        // Passou do teto: saem as usadas há mais tempo, nunca a que acabou de entrar (ela vai para a tela agora).
        for (oldest, _) in stored.sorted(by: { $0.value.lastUse < $1.value.lastUse })
        where storedBytes > byteLimit && oldest != request {
            remove(oldest)
        }
    }

    private func remove(_ request: ThumbnailRequest) {
        guard let entry = stored.removeValue(forKey: request) else { return }
        storedBytes -= Self.byteCount(of: entry.image)
    }

    private func releaseWaiter(
        _ waiterID: UUID,
        for request: ThumbnailRequest,
        entryID: UUID,
        cancelIfLast: Bool
    ) {
        guard var entry = inFlight[request], entry.id == entryID, entry.waiters.remove(waiterID) != nil else { return }
        guard entry.waiters.isEmpty else {
            inFlight[request] = entry
            return
        }

        inFlight.removeValue(forKey: request)
        if cancelIfLast { entry.task.cancel() }
    }
}
