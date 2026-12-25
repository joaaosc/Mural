import CoreLocation
import Dispatch
import Foundation
import MapKit
import MuralKit
import Observation

/// Resultado vivo em RAM da resolução de um cartão de lugar do Mapas (nunca persistido em disco).
struct ResolvedMapPlace: @unchecked Sendable {
    let place: PlaceInfo
    let placeID: String?
    let mapItem: MKMapItem?
    let resolvedAt: Date

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude)
    }
}

/// Caixa observável individual por cartão de lugar (`dedupeKey`), evitando invalidar os demais cartões do mural.
@MainActor
@Observable
final class MapPlaceEntryBox {
    private(set) var resolved: ResolvedMapPlace?
    private(set) var failed = false

    fileprivate func setResolved(_ value: ResolvedMapPlace?) {
        resolved = value
        if value != nil { failed = false }
    }

    fileprivate func setFailed(_ value: Bool) {
        failed = value
        if value { resolved = nil }
    }
}

/// Cache somente em RAM de resoluções de lugares do MapKit (`MKMapItemRequest` / `MKGeocodingRequest` / links curtos).
///
/// - TTL de 30 minutos com validação na leitura e teto LRU de 200 itens.
/// - Single-flight por `dedupeKey` com cancelamento estruturado.
/// - Expurgo imediato em revogação de consentimento remoto e pressão de memória (`isolated deinit`).
@MainActor
final class MapPlaceResolutionCache {
    static let shared = MapPlaceResolutionCache()

    static let ttl: TimeInterval = 30 * 60
    static let maximumEntries = 200

    private var boxes: [String: MapPlaceEntryBox] = [:]
    private var lruOrder: [String] = []
    private var inFlight: [String: Task<ResolvedMapPlace?, Never>] = [:]
    private var generation = 0
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?

    init(observeMemoryPressure: Bool = true) {
        guard observeMemoryPressure else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.purgeAll()
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    isolated deinit {
        for task in inFlight.values { task.cancel() }
        memoryPressureSource?.cancel()
    }

    func box(for key: String) -> MapPlaceEntryBox {
        if let existing = boxes[key] { return existing }
        let created = MapPlaceEntryBox()
        boxes[key] = created
        return created
    }

    func cached(for key: String, now: Date = .now) -> ResolvedMapPlace? {
        guard let box = boxes[key], let resolved = box.resolved else { return nil }
        if now.timeIntervalSince(resolved.resolvedAt) >= Self.ttl {
            box.setResolved(nil)
            return nil
        }
        return resolved
    }

    /// Registra uma resolução viva em RAM (ex.: recém-escolhida na `PlaceSearchSheet` para exibição imediata no mural).
    func store(_ resolved: ResolvedMapPlace, forKey key: String) {
        touchLRU(key)
        box(for: key).setResolved(resolved)
        trimLRUIfNeeded()
    }

    func invalidate(for snapshot: AppLinkSnapshot) {
        let key = snapshot.dedupeKey
        inFlight[key]?.cancel()
        inFlight[key] = nil
        if let index = lruOrder.firstIndex(of: key) { lruOrder.remove(at: index) }
        boxes[key]?.setResolved(nil)
        boxes[key]?.setFailed(false)
    }

    /// Expurga todo o cache em RAM e cancela consultas em andamento.
    func purgeAll() {
        generation &+= 1
        for task in inFlight.values { task.cancel() }
        inFlight.removeAll()
        lruOrder.removeAll()
        for box in boxes.values {
            box.setResolved(nil)
            box.setFailed(false)
        }
    }

    /// Resolve o lugar em RAM se o mural permite conteúdo remoto. Nunca persiste em `BoardModel`.
    @discardableResult
    func resolve(
        for snapshot: AppLinkSnapshot,
        remoteContentAllowed: Bool,
        resolver: MapLinkResolver = .shared,
        now: Date = .now
    ) async -> ResolvedMapPlace? {
        guard remoteContentAllowed, snapshot.app == .maps, snapshot.hasMapLocationReference else { return nil }
        let key = snapshot.dedupeKey
        if let existing = cached(for: key, now: now) { return existing }
        if let task = inFlight[key] {
            return await withTaskCancellationHandler {
                await task.value
            } onCancel: {
                // Não cancela a tarefa compartilhada caso outro consumidor (cartão/detalhe) também aguarde.
            }
        }
        let currentGeneration = generation
        let task = Task<ResolvedMapPlace?, Never> { @MainActor [weak self] in
            defer {
                if let self, self.generation == currentGeneration { self.inFlight[key] = nil }
            }
            let result = await resolver.resolve(snapshot)
            guard !Task.isCancelled, let self, self.generation == currentGeneration else { return nil }
            switch result {
            case .found(let found):
                let mapItem = found.mapItem ?? Self.makeMapItem(for: found.place)
                let resolved = ResolvedMapPlace(
                    place: found.place, placeID: found.placeID ?? snapshot.map?.placeID, mapItem: mapItem, resolvedAt: Date())
                self.store(resolved, forKey: key)
                return resolved
            case .notFound:
                self.box(for: key).setFailed(true)
                return nil
            case .unavailable:
                return nil
            }
        }
        inFlight[key] = task
        return await task.value
    }

    private func touchLRU(_ key: String) {
        if let index = lruOrder.firstIndex(of: key) { lruOrder.remove(at: index) }
        lruOrder.append(key)
    }

    private func trimLRUIfNeeded() {
        while lruOrder.count > Self.maximumEntries {
            let evicted = lruOrder.removeFirst()
            boxes[evicted]?.setResolved(nil)
        }
    }

    private static func makeMapItem(for place: PlaceInfo) -> MKMapItem? {
        guard place.hasValidCoordinates else { return nil }
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        let address = place.address.flatMap { MKAddress(fullAddress: $0, shortAddress: $0) }
        let item = MKMapItem(location: location, address: address)
        item.name = place.name
        return item
    }
}
