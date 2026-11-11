import AppKit
import MapKit

/// Imagens de mapa dos cartões de lugar, em cache de memória. Uma tarefa por chave, no máximo `maxConcurrent` ao mesmo tempo:
/// um mural com muitos lugares não dispara dezenas de pedidos ao MapKit de uma vez. Quando o último cartão que esperava por uma
/// imagem sai da tela, o pedido é cancelado; uma falha fica registrada por `failureInterval`, para a rolagem não repetir o pedido.
@MainActor
final class MapSnapshotCache {
    static let shared = MapSnapshotCache()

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

    /// Um pedido em andamento e quantos cartões esperam por ele.
    private final class Pending {
        var task: Task<NSImage?, Never>?
        var waiters = 0
    }

    /// Quanto tempo uma falha vale antes de o MapKit ser perguntado de novo.
    static let failureInterval: TimeInterval = 60

    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: [Key: Pending] = [:]
    private var failures: [Key: Date] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let maxConcurrent: Int
    private let render: (Key) async -> NSImage?

    /// O teto de pixels guardados: os mapas de cartões que saíram da tela não passam disso, qualquer que seja o tamanho deles.
    static let defaultByteLimit = 32 * 1024 * 1024

    var byteLimit: Int { cache.totalCostLimit }

    init(
        maxConcurrent: Int = 2, byteLimit: Int = MapSnapshotCache.defaultByteLimit,
        render: @escaping (Key) async -> NSImage? = MapSnapshotCache.renderWithMapKit
    ) {
        self.maxConcurrent = maxConcurrent
        self.render = render
        cache.countLimit = 60
        cache.totalCostLimit = byteLimit
    }

    func cachedImage(for key: Key) -> NSImage? { cache.object(forKey: key.cacheName) }

    func image(for key: Key, now: Date = Date()) async -> NSImage? {
        if let cached = cachedImage(for: key) { return cached }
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
        pending.task = Task { @MainActor [self] () -> NSImage? in
            await acquire()
            defer { release() }
            let image = Task.isCancelled ? nil : await render(key)
            if inFlight[key] === pending { inFlight[key] = nil }
            if let image {
                cache.setObject(image, forKey: key.cacheName, cost: key.byteCost)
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
        let result: ImageBox = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                snapshotter.snapshotter.start { snapshot, _ in
                    continuation.resume(returning: ImageBox(image: snapshot.map { withPin($0.image, scale: key.scale) }))
                }
            }
        } onCancel: {
            Task { @MainActor in snapshotter.snapshotter.cancel() }
        }
        return result.image
    }

    /// A imagem sai do callback do MapKit (que roda no ator principal) e volta a ele logo em seguida.
    private struct ImageBox: @unchecked Sendable {
        var image: NSImage?
    }

    /// O `MKMapSnapshotter` só é tocado no ator principal (iniciar e cancelar).
    private struct SnapshotterBox: @unchecked Sendable {
        var snapshotter: MKMapSnapshotter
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
