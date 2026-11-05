import AppKit
import MapKit

/// Imagens de mapa dos cartões de lugar, em cache de memória. Uma tarefa por chave, no máximo `maxConcurrent` ao mesmo tempo:
/// um mural com muitos lugares não dispara dezenas de pedidos ao MapKit de uma vez.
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

        init(latitude: Double, longitude: Double, width: Double, height: Double, isDark: Bool) {
            latitudeE4 = Int((latitude * 10_000).rounded())
            longitudeE4 = Int((longitude * 10_000).rounded())
            self.width = Int(width.rounded())
            self.height = Int(height.rounded())
            self.isDark = isDark
        }

        fileprivate var cacheName: NSString { "\(latitudeE4),\(longitudeE4),\(width)x\(height),\(isDark)" as NSString }
    }

    private let cache = NSCache<NSString, NSImage>()
    private var inFlight: [Key: Task<NSImage?, Never>] = [:]
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private let maxConcurrent: Int
    private let render: (Key) async -> NSImage?

    init(maxConcurrent: Int = 2, render: @escaping (Key) async -> NSImage? = MapSnapshotCache.renderWithMapKit) {
        self.maxConcurrent = maxConcurrent
        self.render = render
        cache.countLimit = 60
    }

    func cachedImage(for key: Key) -> NSImage? { cache.object(forKey: key.cacheName) }

    func image(for key: Key) async -> NSImage? {
        if let cached = cachedImage(for: key) { return cached }
        if let task = inFlight[key] { return await task.value }
        // Tarefa solta de quem pediu: cancelar a view que pediu não deve derrubar a de quem também espera.
        let task = Task { @MainActor [self] () -> NSImage? in
            await acquire()
            defer { release() }
            let image = await render(key)
            if let image { cache.setObject(image, forKey: key.cacheName) }
            inFlight[key] = nil
            return image
        }
        inFlight[key] = task
        return await task.value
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

    /// Região de ~600 m ao redor do ponto, com o pino por cima, no centro. Falha (sem rede, sem mapa) devolve `nil`.
    static func renderWithMapKit(_ key: Key) async -> NSImage? {
        let center = CLLocationCoordinate2D(latitude: Double(key.latitudeE4) / 10_000, longitude: Double(key.longitudeE4) / 10_000)
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: center, latitudinalMeters: 600, longitudinalMeters: 600)
        options.size = NSSize(width: key.width, height: key.height)
        options.appearance = NSAppearance(named: key.isDark ? .darkAqua : .aqua)
        let snapshotter = MKMapSnapshotter(options: options)
        let result: ImageBox = await withCheckedContinuation { continuation in
            snapshotter.start { snapshot, _ in continuation.resume(returning: ImageBox(image: snapshot.map { withPin($0.image) })) }
        }
        return result.image
    }

    /// A imagem sai do callback do MapKit (que roda no ator principal) e volta a ele logo em seguida.
    private struct ImageBox: @unchecked Sendable {
        var image: NSImage?
    }

    /// O pino vermelho com a ponta no centro da imagem (o centro é o ponto pedido).
    private static func withPin(_ map: NSImage) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
            .applying(.init(paletteColors: [.systemRed]))
        let pin = NSImage(systemSymbolName: "mappin", accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        return NSImage(size: map.size, flipped: false) { rect in
            map.draw(in: rect)
            if let pin {
                pin.draw(in: NSRect(x: rect.midX - pin.size.width / 2, y: rect.midY, width: pin.size.width, height: pin.size.height))
            }
            return true
        }
    }
}
