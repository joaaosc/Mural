import AppKit
import Dispatch
import MapKit

/// Imagens de mapa dos cartões de lugar, em cache de memória com TTL de 30 minutos. Uma tarefa por chave, no máximo `maxConcurrent`
/// ao mesmo tempo: um mural com muitos lugares não dispara dezenas de pedidos ao MapKit de uma vez. Expurga sob pressão de memória
/// (`isolated deinit`) e ao revogar o consentimento remoto de um mural.
@MainActor
final class MapSnapshotCache {
    static let shared = MapSnapshotCache()

    /// Tempo máximo de permanência em RAM de um snapshot renderizado (Anexo 6 §2.5).
    static let ttl: TimeInterval = 30 * 60

    /// Coordenada arredondada a 0,0001° (~11 m), tamanho do mapa em pontos e aparência.
    struct Key: Hashable, Sendable {
        var latitudeE4: Int
        var longitudeE4: Int
        var width: Int
        var height: Int
        var isDark: Bool
        /// Escala da tela: o pino é rasterizado nela, e trocar de tela refaz a imagem.
        var scale: Int

        init(latitude: Double, longitude: Double, width: Double, height: Double, isDark: Bool, scale: Double = 2) {
            latitudeE4 = Int((latitude * 10_000).rounded())
            longitudeE4 = Int((longitude * 10_000).rounded())
            self.width = Int(width.rounded())
            self.height = Int(height.rounded())
            self.isDark = isDark
            self.scale = max(1, Int(scale.rounded()))
        }

        /// Os bytes de pixels da imagem (RGBA) que este pedido gera: o custo dela no cache.
        var byteCost: Int { width * scale * height * scale * 4 }

        fileprivate var cacheName: NSString { "\(latitudeE4),\(longitudeE4),\(width)x\(height),\(isDark),\(scale)" as NSString }
    }

    private final class CachedEntry {
        let image: NSImage
        let storedAt: Date

        init(image: NSImage, storedAt: Date) {
            self.image = image
            self.storedAt = storedAt
        }
    }

    /// Um pedido em andamento e quantos cartões esperam por ele.
    private final class Pending {
        var task: Task<NSImage?, Never>?
        var waiters = 0
    }

    /// Quanto tempo uma falha vale antes de o MapKit ser perguntado de novo.
    static let failureInterval: TimeInterval = 60

    private let cache = NSCache<NSString, CachedEntry>()
    private var inFlight: [Key: Pending] = [:]
    private var failures: [Key: Date] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let maxConcurrent: Int
    private let render: (Key) async -> NSImage?
    private var generation = 0
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?

    /// O teto de pixels guardados: os mapas de cartões que saíram da tela não passam disso, qualquer que seja o tamanho deles.
    static let defaultByteLimit = 32 * 1024 * 1024

    var byteLimit: Int { cache.totalCostLimit }

    init(
        maxConcurrent: Int = 2, byteLimit: Int = MapSnapshotCache.defaultByteLimit,
        observeMemoryPressure: Bool = true,
        render: @escaping (Key) async -> NSImage? = MapSnapshotCache.renderWithMapKit
    ) {
        self.maxConcurrent = maxConcurrent
        self.render = render
        cache.countLimit = 60
        cache.totalCostLimit = byteLimit
        if observeMemoryPressure {
            let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
            source.setEventHandler { [weak self] in
                Task { @MainActor [weak self] in
                    self?.purgeAll()
                }
            }
            source.resume()
            memoryPressureSource = source
        }
    }

    isolated deinit {
        for pending in inFlight.values { pending.task?.cancel() }
        memoryPressureSource?.cancel()
    }

    /// Expurga todo o cache em RAM e cancela renders em andamento (revogação de consentimento ou pressão de memória).
    func purgeAll() {
        generation &+= 1
        cache.removeAllObjects()
        for pending in inFlight.values { pending.task?.cancel() }
        inFlight.removeAll()
        failures.removeAll()
    }

    /// "Atualizar" do cartão: esquece as falhas lembradas por 60 s, para a imagem ser pedida já.
    func forgetFailures() { failures.removeAll() }

    #if DEBUG
    func setCachedImage(_ image: NSImage?, for key: Key, storedAt: Date = Date()) {
        if let image {
            cache.setObject(CachedEntry(image: image, storedAt: storedAt), forKey: key.cacheName, cost: key.byteCost)
        } else {
            cache.removeObject(forKey: key.cacheName)
        }
    }
    #endif

    func cachedImage(for key: Key, now: Date = Date()) -> NSImage? {
        guard let entry = cache.object(forKey: key.cacheName) else { return nil }
        if now.timeIntervalSince(entry.storedAt) >= Self.ttl {
            cache.removeObject(forKey: key.cacheName)
            return nil
        }
        return entry.image
    }

    /// Quanto falta para a imagem guardada vencer; `nil` se não há imagem válida.
    func timeToLive(for key: Key, now: Date = Date()) -> TimeInterval? {
        guard cachedImage(for: key, now: now) != nil, let entry = cache.object(forKey: key.cacheName) else { return nil }
        return Self.ttl - now.timeIntervalSince(entry.storedAt)
    }

    func image(for key: Key, now: Date = Date()) async -> NSImage? {
        if let cached = cachedImage(for: key, now: now) { return cached }
        if let failed = failures[key], now.timeIntervalSince(failed) < Self.failureInterval { return nil }
        let pending = inFlight[key] ?? start(key)
        pending.waiters += 1
        return await withTaskCancellationHandler {
            await pending.task?.value
        } onCancel: {
            Task { @MainActor [self] in abandon(pending, key: key) }
        }
    }

    /// Tarefa solta de quem pediu: cancelar uma view não derruba a de quem também espera; só o último a sair cancela o render.
    private func start(_ key: Key) -> Pending {
        let pending = Pending()
        let currentGeneration = generation
        pending.task = Task { @MainActor [self] () -> NSImage? in
            await acquire()
            defer { release() }
            let image = Task.isCancelled ? nil : await render(key)
            if inFlight[key] === pending { inFlight[key] = nil }
            guard generation == currentGeneration else { return nil }
            if let image {
                cache.setObject(CachedEntry(image: image, storedAt: Date()), forKey: key.cacheName, cost: key.byteCost)
            } else if !Task.isCancelled {
                failures[key] = Date()
            }
            return image
        }
        inFlight[key] = pending
        return pending
    }

    private func abandon(_ pending: Pending, key: Key) {
        pending.waiters -= 1
        guard pending.waiters <= 0 else { return }
        pending.task?.cancel()
        if inFlight[key] === pending { inFlight[key] = nil }
    }

    private func acquire() async {
        if running < maxConcurrent {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }

    // MARK: MapKit

    /// Região de ~600 m ao redor do ponto, sem detalhes (relevo plano, cores suaves, nenhum ponto de interesse), com o pino por cima,
    /// no centro. Falha (sem rede, sem mapa) devolve `nil`. No macOS o `MKMapSnapshotter.Options` não tem `scale`: o MapKit usa a
    /// escala da tela, e o pino é rasterizado na mesma (`key.scale`).
    static func renderWithMapKit(_ key: Key) async -> NSImage? {
        let center = CLLocationCoordinate2D(latitude: Double(key.latitudeE4) / 10_000, longitude: Double(key.longitudeE4) / 10_000)
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, latitudinalMeters: 600, longitudinalMeters: 600)
        options.size = NSSize(width: key.width, height: key.height)
        options.appearance = NSAppearance(named: key.isDark ? .darkAqua : .aqua)
        // Mapa sem detalhes: o pino é o único destaque. O filtro vai na configuração, porque o `pointOfInterestFilter` do `Options`
        // está obsoleto ("Use preferredConfiguration") e o `showsBuildings` não vale mais; o relevo plano já tira os prédios em 3D.
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        let snapshotter = SnapshotterBox(snapshotter: MKMapSnapshotter(options: options))
        return await withTaskCancellationHandler {
            guard !Task.isCancelled, let snapshot = try? await snapshotter.snapshotter.start() else { return nil }
            return withPin(snapshot.image, scale: key.scale)
        } onCancel: {
            Task { @MainActor in snapshotter.snapshotter.cancel() }
        }
    }

    @MainActor private final class SnapshotterBox {
        let snapshotter: MKMapSnapshotter
        init(snapshotter: MKMapSnapshotter) { self.snapshotter = snapshotter }
    }

    /// O pino vermelho com a ponta no centro da imagem (o centro é o ponto pedido). Rasteriza UMA vez, numa imagem de bitmap na
    /// escala da tela: um `NSImage(drawingHandler:)` redesenharia o mapa e o símbolo a cada exibição.
    static func withPin(_ map: NSImage, scale: Int) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
            .applying(.init(paletteColors: [.systemRed]))
        let pin = NSImage(systemSymbolName: "mappin", accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        let size = map.size
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return map }
        // O tamanho em pontos diferente do em pixels faz o contexto desenhar em pontos. Tem de valer ANTES de criar o contexto, que
        // fixa a escala ao nascer: criado antes, desenhava em pixels e o mapa ocupava só ¼ da imagem numa tela Retina.
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return map }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let rect = NSRect(origin: .zero, size: size)
        map.draw(in: rect)
        if let pin {
            pin.draw(in: NSRect(x: rect.midX - pin.size.width / 2, y: rect.midY, width: pin.size.width, height: pin.size.height))
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
