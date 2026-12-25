import CoreLocation
import Foundation
import MapKit
import MuralKit
import Observation

/// O lugar que um link do Mapas acabou apontando (mantido apenas em RAM).
/// Fica no ator principal: o `MKMapItem` não é `Sendable`.
@MainActor
struct MapResolution: @MainActor Equatable {
    var place: PlaceInfo
    var placeID: String?
    /// Item vivo do MapKit em RAM, usado por `Marker(item:)` e `.mapItemDetailPopover`; nunca persistido nem comparado em igualdade.
    var mapItem: MKMapItem?

    init(place: PlaceInfo, placeID: String? = nil, mapItem: MKMapItem? = nil) {
        self.place = place
        self.placeID = placeID
        self.mapItem = mapItem
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.place == rhs.place && lhs.placeID == rhs.placeID
    }
}

/// O resultado de tentar localizar: só `.notFound` é definitivo (o link não aponta para lugar nenhum) e vira o aviso gravado no
/// cartão; `.unavailable` (sem rede, servidor fora do ar, limite do MapKit) não grava nada e o cartão tenta de novo depois.
@MainActor
enum MapResolveResult: @MainActor Equatable {
    case found(MapResolution)
    case notFound
    case unavailable
}

/// Descobre o lugar de um cartão de Mapas que veio sem coordenadas: link curto (`maps.apple/p/…`), `place-id` ou só um endereço.
/// Tudo vai à rede (Apple), então quem chama só pede com a permissão de conteúdo remoto. Link que já traz as coordenadas não faz
/// nada.
struct MapLinkResolver: Sendable {
    /// O resolvedor do app: sessão e teto de resoluções em voo compartilhados por todos os cartões.
    static let shared = MapLinkResolver()
    /// Uma sessão só (efêmera: sem cookies nem cache), em vez de uma por cartão.
    static let sharedSession = makeSession()
    /// No máximo 3 resoluções ao mesmo tempo: um mural com muitos lugares não dispara dezenas de pedidos de uma vez.
    static let limiter = ResolveLimiter(limit: 3)

    /// Hosts de link curto: o único tipo de endereço que pede rede para virar um lugar.
    var shortLinkHosts: Set<String> = ["maps.apple"]
    /// Hosts para os quais um redirecionamento do link curto pode levar.
    var allowedHosts: Set<String> = ["maps.apple", "maps.apple.com"]
    var isAllowedAddress: @Sendable (URL) -> Bool = { NetworkAddressPolicy.isPublicWebAddress($0) }
    var session: URLSession = MapLinkResolver.sharedSession
    /// `place-id` → lugar (`MKMapItemRequest`).
    var lookup: @MainActor @Sendable (String) async -> MapResolveResult = { await MapKitLookup.item(identifier: $0) }
    /// Endereço escrito → lugar (`MKGeocodingRequest`).
    var geocode: @MainActor @Sendable (String) async -> MapResolveResult = {
        #if DEBUG
        await LaunchConfiguration.isUITesting ? MapLinkResolver.uiTestingGeocode($0) : MapKitLookup.geocode($0)
        #else
        await MapKitLookup.geocode($0)
        #endif
    }
    #if DEBUG
    /// Nos testes de interface não há rede: o geocódigo devolve sempre o mesmo lugar (centro de São Paulo).
    static let uiTestingGeocode: @MainActor @Sendable (String) async -> MapResolveResult = { _ in
        .found(MapResolution(place: PlaceInfo(latitude: -23.5505, longitude: -46.6333, address: "São Paulo, SP")))
    }
    #endif

    /// Teto de redirecionamentos seguidos do link curto.
    static let maximumRedirects = 3
    /// Subtítulo gravado quando o link não aponta para lugar nenhum; o cartão não tenta de novo até a pessoa pedir "Atualizar".
    static let failureSubtitle = "Não foi possível localizar"

    /// Falta o lugar de um cartão do Tempo com cidade digitada: quem o acha é a lista de cidades do app (`GeoNamesCityStore`), nunca o
    /// MapKit. O Mapas resolve só em memória, no `MapPlaceResolutionCache`.
    static func needsResolution(_ snapshot: AppLinkSnapshot, remoteAllowed: Bool, isReadOnly: Bool) -> Bool {
        snapshot.app == .weather && snapshot.place == nil && snapshot.subtitle != failureSubtitle && remoteAllowed && !isReadOnly
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 10
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }

    /// Falha de dentro do seguimento do link curto.
    private enum Stop: Error {
        case notFound
        case unavailable
    }

    func resolve(_ snapshot: AppLinkSnapshot) async -> MapResolveResult {
        if let place = snapshot.place, place.hasValidCoordinates { return .found(MapResolution(place: place)) }
        await Self.limiter.acquire()
        let result = Task.isCancelled ? MapResolveResult.unavailable : await resolveUncapped(snapshot)
        await Self.limiter.release()
        return result
    }

    private func resolveUncapped(_ snapshot: AppLinkSnapshot) async -> MapResolveResult {
        if let placeID = snapshot.map?.placeID {
            return await lookup(placeID)
        }
        var url = snapshot.url
        if let host = url.host(percentEncoded: false)?.lowercased(), shortLinkHosts.contains(host) {
            let final: URL
            do { final = try await followShortLink(url) } catch Stop.unavailable { return .unavailable } catch { return .notFound }
            guard let draft = AppLinkClassifier.classify(final), draft.app == .maps else { return .notFound }
            url = final
        }
        let query = Self.query(of: url)
        if let identifier = query["place-id"] { return await lookup(identifier) }
        if let inlinePlace = Self.placeFromQuery(query) {
            return .found(MapResolution(place: inlinePlace))
        }
        guard let text = query["address"] ?? query["q"] ?? query["name"] else { return .notFound }
        let geocoded = await geocode(text)
        guard case .found(var found) = geocoded else { return geocoded }
        // O nome do link vale mais que o do mapa, que pode ser uma rua.
        if let name = query["name"] { found.place.name = name }
        return .found(found)
    }

    /// Extrai coordenadas da URL colada apenas em RAM (nunca gravadas em `AppLinkSnapshot.place`).
    private static func placeFromQuery(_ query: [String: String]) -> PlaceInfo? {
        guard let raw = query["coordinate"] ?? query["ll"] else { return nil }
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2,
            let latitude = Double(parts[0].trimmingCharacters(in: .whitespaces)),
            let longitude = Double(parts[1].trimmingCharacters(in: .whitespaces))
        else { return nil }
        let label = query["name"] ?? query["q"]
        let address = query["address"]
        let place = PlaceInfo(latitude: latitude, longitude: longitude, name: label, address: address)
        return place.hasValidCoordinates ? place : nil
    }

    /// Segue o link curto à mão, até `maximumRedirects` saltos, só para hosts permitidos: nenhum salto automático do sistema. Para no
    /// primeiro endereço que não é mais de link curto (o do Mapas completo), sem pedi-lo. Erro de rede e resposta 429/5xx são
    /// passageiros; o resto (host recusado, sem `Location`, teto de saltos) é definitivo.
    private func followShortLink(_ start: URL) async throws -> URL {
        var current = start
        for _ in 0...Self.maximumRedirects {
            guard current.scheme?.lowercased() == "https", let host = current.host(percentEncoded: false)?.lowercased(),
                allowedHosts.contains(host), isAllowedAddress(current)
            else { throw Stop.notFound }
            var request = URLRequest(url: current, timeoutInterval: 10)
            request.httpMethod = "HEAD"
            let response: URLResponse
            do { (_, response) = try await session.data(for: request, delegate: NoRedirects()) } catch { throw Stop.unavailable }
            guard let http = response as? HTTPURLResponse else { throw Stop.unavailable }
            if http.statusCode == 429 || http.statusCode >= 500 { throw Stop.unavailable }
            guard (300..<400).contains(http.statusCode) else { return current }
            guard let location = http.value(forHTTPHeaderField: "Location"),
                let next = URL(string: location, relativeTo: current)?.absoluteURL,
                next.scheme?.lowercased() == "https", let nextHost = next.host(percentEncoded: false)?.lowercased(),
                allowedHosts.contains(nextHost)
            else { throw Stop.notFound }
            if !shortLinkHosts.contains(nextHost) { return next }
            current = next
        }
        throw Stop.notFound
    }

    private static func query(of url: URL) -> [String: String] {
        var values: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            if let value = item.value, !value.isEmpty, values[item.name.lowercased()] == nil { values[item.name.lowercased()] = value }
        }
        return values
    }
}

/// "Atualizar" do menu do cartão: faz só aquele cartão tentar de novo.
@MainActor
final class MapResolveRetry {
    static let shared = MapResolveRetry()

    @Observable
    final class Counter {
        fileprivate(set) var value = 0
    }

    private var counters: [UUID: Counter] = [:]

    /// Quantas vezes a pessoa pediu "Atualizar" neste cartão; só ele é reavaliado.
    func tick(for itemID: UUID) -> Int { counter(itemID).value }

    func request(itemID: UUID) {
        counter(itemID).value &+= 1
    }

    private func counter(_ itemID: UUID) -> Counter {
        if let existing = counters[itemID] { return existing }
        let created = Counter()
        counters[itemID] = created
        return created
    }
}

/// Contador de resoluções em voo: quem passa do teto espera a vez.
actor ResolveLimiter {
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func acquire() async {
        if running < limit {
            running += 1
        } else {
            await withCheckedContinuation { waiters.append($0) }
        }
    }

    func release() {
        if waiters.isEmpty { running -= 1 } else { waiters.removeFirst().resume() }
    }
}

/// Recusa todo redirecionamento automático: o resolvedor lê o `Location` e decide por conta própria. `nonisolated`: o `URLSession`
/// chama o delegado numa fila de fundo, e o alvo é `MainActor` por padrão (um delegado isolado ao ator principal derruba o app).
nonisolated final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// Leva um pedido do MapKit ao fechamento de cancelamento, que volta ao ator principal para cancelar.
@MainActor
final class MainActorBox<Value> {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// As consultas ao MapKit, no ator principal (as chamadas respondem nele).
@MainActor
enum MapKitLookup {
    static func item(identifier: String) async -> MapResolveResult {
        guard let id = MKMapItem.Identifier(rawValue: identifier) else { return .notFound }
        let box = MainActorBox(MKMapItemRequest(mapItemIdentifier: id))
        return await withTaskCancellationHandler {
            do { return result([try await box.value.mapItem], nil) } catch { return result(nil, error) }
        } onCancel: {
            Task { @MainActor in box.value.cancel() }
        }
    }

    static func geocode(_ address: String) async -> MapResolveResult {
        guard let box = MKGeocodingRequest(addressString: address).map(MainActorBox.init) else { return .notFound }
        return await withTaskCancellationHandler {
            do { return result(try await box.value.mapItems, nil) } catch { return result(nil, error) }
        } onCancel: {
            Task { @MainActor in box.value.cancel() }
        }
    }

    /// Erro que não é "lugar inexistente" (rede, limite de pedidos) é passageiro; resposta sem coordenada válida é definitiva.
    private static func result(_ items: [MKMapItem]?, _ error: Error?) -> MapResolveResult {
        if let first = items?.first { return resolution(from: first).map(MapResolveResult.found) ?? .notFound }
        guard let error else { return .notFound }
        return (error as? MKError)?.code == .placemarkNotFound ? .notFound : .unavailable
    }

    /// Também usado pela busca de lugares da folha de Mapas/Tempo: um só mapeamento de `MKMapItem` para `PlaceInfo`.
    static func resolution(from item: MKMapItem) -> MapResolution? {
        let location = item.location.coordinate
        let place = PlaceInfo(
            latitude: location.latitude, longitude: location.longitude, name: item.name,
            address: item.addressRepresentations?.fullAddress(includingRegion: false, singleLine: true))
        return place.hasValidCoordinates ? MapResolution(place: place, placeID: item.identifier?.rawValue, mapItem: item) : nil
    }
}
