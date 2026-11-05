import AppKit
import CoreLocation
import Foundation
import MuralKit
import Observation

/// Busca e guarda a previsão em memória. A coordenada é arredondada a 0,01° (cerca de 1 km): lugares próximos dividem o cache.
/// A previsão vale até `expires`; pedidos iguais em voo viram um só; depois de uma falha, a mesma coordenada espera 10 s.
@MainActor
@Observable
final class WeatherCenter {
    static let shared = WeatherCenter(
        provider: LaunchConfiguration.isUITesting ? FakeWeather() : WeatherKitService(),
        loadImage: LaunchConfiguration.isUITesting ? WeatherCenter.noImage : WeatherCenter.downloadImage)

    struct Key: Hashable {
        var latitude: Int
        var longitude: Int

        init(_ place: PlaceInfo) {
            latitude = Int((place.latitude * 100).rounded())
            longitude = Int((place.longitude * 100).rounded())
        }
    }

    static let failureBackoff: TimeInterval = 10

    /// Sobe a cada previsão nova: quem leu `cached` é reavaliado.
    private(set) var revision = 0
    @ObservationIgnored private let provider: any WeatherProviding
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let loadImage: @Sendable (URL) async -> Data?
    @ObservationIgnored private var entries: [Key: WeatherCardData] = [:]
    @ObservationIgnored private var failures: [Key: Date] = [:]
    @ObservationIgnored private var inFlight: [Key: Task<WeatherCardData?, Never>] = [:]
    @ObservationIgnored private var images: [URL: NSImage] = [:]

    init(
        provider: any WeatherProviding, now: @escaping () -> Date = { .now },
        loadImage: @escaping @Sendable (URL) async -> Data? = { _ in nil }
    ) {
        self.provider = provider
        self.now = now
        self.loadImage = loadImage
    }

    /// A previsão guardada e ainda válida, sem rede.
    func cached(for place: PlaceInfo) -> WeatherCardData? {
        _ = revision
        guard let data = entries[Key(place)], data.expires > now() else { return nil }
        return data
    }

    /// A previsão do lugar: do cache se vale; senão da rede. `nil` se não deu (e então não tenta de novo por 10 s).
    func forecast(for place: PlaceInfo) async -> WeatherCardData? {
        guard place.hasValidCoordinates else { return nil }
        if let data = cached(for: place) { return data }
        let key = Key(place)
        if let task = inFlight[key] { return await task.value }
        if let failed = failures[key], now().timeIntervalSince(failed) < Self.failureBackoff { return entries[key] }
        let provider = self.provider
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let task = Task { try? await provider.forecast(for: location) }
        inFlight[key] = task
        let data = await task.value
        inFlight[key] = nil
        if let data {
            entries[key] = data
            failures[key] = nil
            revision += 1
        } else {
            failures[key] = now()
        }
        // Falhou: o último valor conhecido (já vencido) ainda é melhor que nada.
        return data ?? entries[key]
    }

    /// A marca da Apple, baixada uma vez por endereço.
    func mark(at url: URL) async -> NSImage? {
        if let image = images[url] { return image }
        guard let data = await loadImage(url), let image = NSImage(data: data) else { return nil }
        images[url] = image
        return image
    }

    nonisolated static let noImage: @Sendable (URL) async -> Data? = { _ in nil }

    nonisolated static func downloadImage(_ url: URL) async -> Data? {
        guard url.scheme?.lowercased() == "https", let (data, response) = try? await URLSession.shared.data(from: url),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return data
    }
}
