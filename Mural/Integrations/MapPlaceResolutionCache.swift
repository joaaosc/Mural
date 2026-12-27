import CoreLocation
import Dispatch
import Foundation
import MapKit
import MuralKit
import Observation

/// Resultado vivo em RAM da resolução de um cartão de lugar do Mapas (nunca persistido em disco).
/// Fica no ator principal: o `MKMapItem` não é `Sendable`.
@MainActor
struct ResolvedMapPlace {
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

    /// Sobe quando o que estava guardado é descartado (30 minutos, revogação, memória, "Atualizar"): o cartão à vista resolve de novo.
    private(set) var discards = 0

    fileprivate func setResolved(_ value: ResolvedMapPlace?) {
        resolved = value
        if value != nil { failed = false }
    }

    /// `wasLoading`: a consulta foi cancelada no meio, e quem esperava por ela precisa pedir outra.
    fileprivate func discard(wasLoading: Bool = false) {
        guard resolved != nil || failed || wasLoading else { return }
        resolved = nil
        failed = false
        discards &+= 1
    }

    fileprivate func setFailed(_ value: Bool) {
        failed = value
        if value { resolved = nil }
    }
}

/// Cache somente em RAM de resoluções de lugares do MapKit (`MKMapItemRequest` / `MKGeocodingRequest` / links curtos).
///
/// - TTL de 30 minutos com validação na leitura e teto LRU de 200 itens.
/// - Uma consulta por `dedupeKey`, dividida por quem pediu; quando o último desiste, ela é cancelada.
/// - Expurgo imediato em revogação de consentimento remoto e pressão de memória (`isolated deinit`).
@MainActor
final class MapPlaceResolutionCache {
    static let shared = MapPlaceResolutionCache()

    static let ttl: TimeInterval = 30 * 60
    static let maximumEntries = 200
    /// Depois de uma falha passageira (sem rede, serviço ocupado), o mesmo lugar espera isto antes de outra consulta.
    static let failureBackoff: TimeInterval = 30

    private var boxes: [String: MapPlaceEntryBox] = [:]
    private var lruOrder: [String] = []
    /// Uma consulta em andamento e quantos esperam por ela.
    private final class Pending {
        var task: Task<ResolvedMapPlace?, Never>?
        var waiters = 0
    }

    private var inFlight: [String: Pending] = [:]
    private var unavailableSince: [String: Date] = [:]
    private var expiration: Task<Void, Never>?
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
        for pending in inFlight.values { pending.task?.cancel() }
        expiration?.cancel()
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
            box.discard()
            return nil
        }
        return resolved
    }

    /// Descarta o que passou do prazo mesmo sem ninguém ler: quem está na tela mostra a caixa, e não uma cópia, então perde o dado aqui.
    func discardExpired(now: Date = .now) {
        for key in lruOrder { _ = cached(for: key, now: now) }
        lruOrder.removeAll { boxes[$0]?.resolved == nil }
        scheduleExpiration(now: now)
    }

    private func scheduleExpiration(now: Date = .now) {
        expiration?.cancel()
        expiration = nil
        guard let oldest = boxes.values.compactMap({ $0.resolved?.resolvedAt }).min() else { return }
        let delay = max(1, Self.ttl - now.timeIntervalSince(oldest))
        expiration = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.discardExpired()
        }
    }

    /// Registra uma resolução viva em RAM (ex.: recém-escolhida na `PlaceSearchSheet` para exibição imediata no mural).
    func store(_ resolved: ResolvedMapPlace, forKey key: String) {
        touchLRU(key)
        unavailableSince[key] = nil
        box(for: key).setResolved(resolved)
        trimLRUIfNeeded()
        // O prazo do mais antigo não muda quando entra um mais novo.
        if expiration == nil { scheduleExpiration() }
    }

    func invalidate(for snapshot: AppLinkSnapshot) {
        let key = snapshot.dedupeKey
        let pending = inFlight.removeValue(forKey: key)
        pending?.task?.cancel()
        unavailableSince[key] = nil
        if let index = lruOrder.firstIndex(of: key) { lruOrder.remove(at: index) }
        boxes[key]?.discard(wasLoading: pending != nil)
    }

    /// Expurga todo o cache em RAM e cancela consultas em andamento.
    func purgeAll() {
        let loading = Set(inFlight.keys)
        for pending in inFlight.values { pending.task?.cancel() }
        inFlight.removeAll()
        unavailableSince.removeAll()
        expiration?.cancel()
        expiration = nil
        lruOrder.removeAll()
        for (key, box) in boxes { box.discard(wasLoading: loading.contains(key)) }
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
        // "Não encontrado" só muda se a pessoa pedir ("Atualizar"); a falha passageira espera o prazo.
        if boxes[key]?.failed == true { return nil }
        if let failure = unavailableSince[key], now.timeIntervalSince(failure) < Self.failureBackoff { return nil }
        let pending = inFlight[key] ?? start(key, snapshot: snapshot, resolver: resolver)
        pending.waiters += 1
        return await withTaskCancellationHandler {
            await pending.task?.value
        } onCancel: {
            Task { @MainActor [self] in abandon(pending, key: key) }
        }
    }

    private func start(_ key: String, snapshot: AppLinkSnapshot, resolver: MapLinkResolver) -> Pending {
        let pending = Pending()
        pending.task = Task { [weak self] in
            let result = await resolver.resolve(snapshot)
            // Só a consulta que ainda é a do cartão publica: "Atualizar" e a revogação a tiram de `inFlight`.
            guard !Task.isCancelled, let self, self.inFlight[key] === pending else { return nil }
            self.inFlight[key] = nil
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
                self.unavailableSince[key] = .now
                return nil
            }
        }
        inFlight[key] = pending
        return pending
    }

    /// Quem pediu desistiu (cartão saiu da tela); a consulta só é cancelada quando não resta ninguém.
    private func abandon(_ pending: Pending, key: String) {
        pending.waiters -= 1
        guard pending.waiters <= 0 else { return }
        pending.task?.cancel()
        if inFlight[key] === pending { inFlight[key] = nil }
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
