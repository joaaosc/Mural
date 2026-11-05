import CoreLocation
import Foundation
import MapKit
import MuralKit

/// O lugar que um link do Mapas acabou apontando.
struct MapResolution: Equatable, Sendable {
    var place: PlaceInfo
}

/// Descobre o lugar de um cartão de Mapas que veio sem coordenadas: link curto (`maps.apple/p/…`), `place-id` ou só um endereço.
/// Tudo vai à rede (Apple), então quem chama só pede com a permissão de conteúdo remoto. Link que já traz as coordenadas não faz
/// nada.
struct MapLinkResolver: Sendable {
    /// Hosts de link curto: o único tipo de endereço que pede rede para virar um lugar.
    var shortLinkHosts: Set<String> = ["maps.apple"]
    /// Hosts para os quais um redirecionamento do link curto pode levar.
    var allowedHosts: Set<String> = ["maps.apple", "maps.apple.com"]
    var isAllowedAddress: @Sendable (URL) -> Bool = { NetworkAddressPolicy.isPublicWebAddress($0) }
    var session: URLSession = MapLinkResolver.makeSession()
    /// `place-id` → lugar (`MKMapItemRequest`).
    var lookup: @Sendable (String) async -> MapResolution? = { await MapKitLookup.item(identifier: $0) }
    /// Endereço escrito → lugar (`MKGeocodingRequest`).
    var geocode: @Sendable (String) async -> MapResolution? = { await MapKitLookup.geocode($0) }

    /// Teto de redirecionamentos seguidos do link curto.
    static let maximumRedirects = 3
    /// Subtítulo gravado quando não deu para localizar; o cartão não tenta de novo até a pessoa pedir "Atualizar".
    static let failureSubtitle = "Não foi possível localizar"

    /// Falta o lugar, ainda não falhou (o aviso gravado vale até "Atualizar"), é permitido buscar na rede e o mural aceita gravar.
    static func needsResolution(_ snapshot: AppLinkSnapshot, remoteAllowed: Bool, isReadOnly: Bool) -> Bool {
        snapshot.app == .maps && snapshot.place == nil && snapshot.subtitle != failureSubtitle && remoteAllowed && !isReadOnly
    }

    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 10
        return URLSession(configuration: configuration)
    }

    func resolve(_ snapshot: AppLinkSnapshot) async -> MapResolution? {
        if let place = snapshot.place, place.hasValidCoordinates { return MapResolution(place: place) }
        var url = snapshot.url
        if let host = url.host(percentEncoded: false)?.lowercased(), shortLinkHosts.contains(host) {
            guard let final = await followShortLink(url), let draft = AppLinkClassifier.classify(final), draft.app == .maps else {
                return nil
            }
            if let place = draft.place { return MapResolution(place: place) }
            url = final
        }
        let query = Self.query(of: url)
        if let identifier = query["place-id"] { return await lookup(identifier) }
        guard let text = query["address"] ?? query["q"] ?? query["name"] else { return nil }
        guard var found = await geocode(text) else { return nil }
        // O nome do link vale mais que o do mapa, que pode ser uma rua.
        if let name = query["name"] { found.place.name = name }
        return found
    }

    /// Segue o link curto à mão, até `maximumRedirects` saltos, só para hosts permitidos: nenhum salto automático do sistema. Para no
    /// primeiro endereço que não é mais de link curto (o do Mapas completo), sem pedi-lo.
    private func followShortLink(_ start: URL) async -> URL? {
        var current = start
        for _ in 0...Self.maximumRedirects {
            guard current.scheme?.lowercased() == "https", let host = current.host(percentEncoded: false)?.lowercased(),
                allowedHosts.contains(host), isAllowedAddress(current)
            else { return nil }
            var request = URLRequest(url: current, timeoutInterval: 10)
            request.httpMethod = "HEAD"
            guard let (_, response) = try? await session.data(for: request, delegate: NoRedirects()),
                let http = response as? HTTPURLResponse
            else { return nil }
            guard (300..<400).contains(http.statusCode) else { return current }
            guard let location = http.value(forHTTPHeaderField: "Location"),
                let next = URL(string: location, relativeTo: current)?.absoluteURL,
                next.scheme?.lowercased() == "https", let nextHost = next.host(percentEncoded: false)?.lowercased(),
                allowedHosts.contains(nextHost)
            else { return nil }
            if !shortLinkHosts.contains(nextHost) { return next }
            current = next
        }
        return nil
    }

    private static func query(of url: URL) -> [String: String] {
        var values: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            if let value = item.value, !value.isEmpty, values[item.name.lowercased()] == nil { values[item.name.lowercased()] = value }
        }
        return values
    }
}

/// Recusa todo redirecionamento automático: o resolvedor lê o `Location` e decide por conta própria.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// As consultas ao MapKit, no ator principal (as chamadas respondem nele).
@MainActor
enum MapKitLookup {
    static func item(identifier: String) async -> MapResolution? {
        guard let id = MKMapItem.Identifier(rawValue: identifier) else { return nil }
        let request = MKMapItemRequest(mapItemIdentifier: id)
        return await withCheckedContinuation { continuation in
            request.getMapItem { item, _ in continuation.resume(returning: item.flatMap(resolution(from:))) }
        }
    }

    static func geocode(_ address: String) async -> MapResolution? {
        guard let request = MKGeocodingRequest(addressString: address) else { return nil }
        return await withCheckedContinuation { continuation in
            request.getMapItems { items, _ in continuation.resume(returning: items?.first.flatMap(resolution(from:))) }
        }
    }

    private static func resolution(from item: MKMapItem) -> MapResolution? {
        let location = item.location.coordinate
        let place = PlaceInfo(
            latitude: location.latitude, longitude: location.longitude, name: item.name,
            address: item.addressRepresentations?.fullAddress(includingRegion: false, singleLine: true))
        return place.hasValidCoordinates ? MapResolution(place: place) : nil
    }
}
