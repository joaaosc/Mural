import Foundation
import MuralKit
import Synchronization
import Testing

@testable import Mural

@Suite("Resolver lugares do Mapas")
@MainActor
struct MapLinkResolverTests {
    private func snapshot(_ text: String) throws -> AppLinkSnapshot {
        let url = try #require(URL(string: text))
        return try #require(AppLinkClassifier.classify(url)).snapshot
    }

    private func resolver(_ server: StubServer, geocode: @escaping @Sendable (String) async -> MapResolveResult = { _ in .notFound })
        -> MapLinkResolver
    {
        var resolver = MapLinkResolver()
        resolver.shortLinkHosts = [server.host]
        resolver.allowedHosts = [server.host, "maps.apple.com"]
        resolver.isAllowedAddress = { _ in true }
        resolver.session = StubURLProtocol.session()
        resolver.geocode = geocode
        resolver.lookup = { _ in .notFound }
        return resolver
    }

    @Test("Link com coordenadas não faz rede nem consulta")
    func coordinateInLink() async throws {
        let server = StubServer()
        let found = await resolver(server) { _ in
            Issue.record("não devia geocodificar")
            return .notFound
        }
        .resolve(try snapshot("https://maps.apple.com/place?coordinate=-23.5,-46.6&name=Centro"))
        #expect(found == .found(MapResolution(place: PlaceInfo(latitude: -23.5, longitude: -46.6, name: "Centro"))))
        #expect(server.requests.isEmpty)
    }

    @Test("Link curto segue o redirecionamento até o host do Mapas e lê o lugar")
    func shortLink() async throws {
        let server = StubServer()
        server.respond(
            "/p/abc",
            StubServer.Reply(status: 301, headers: ["Location": "https://maps.apple.com/place?coordinate=-23.5,-46.6&name=Centro"]))
        let short = AppLinkSnapshot(app: .maps, url: server.url("/p/abc"), title: "Mapas")
        let found = await resolver(server).resolve(short)
        guard case .found(let place) = found else {
            Issue.record("esperava um lugar: \(found)")
            return
        }
        #expect(place.place.name == "Centro")
        #expect(server.requestedPaths == ["/p/abc"])
    }

    @Test("Redirecionamento para host fora da lista é recusado")
    func foreignRedirect() async throws {
        let server = StubServer()
        server.respond("/p/abc", StubServer.Reply(status: 301, headers: ["Location": "https://evil.example.com/place?coordinate=1,2"]))
        let short = AppLinkSnapshot(app: .maps, url: server.url("/p/abc"), title: "Mapas")
        #expect(await resolver(server).resolve(short) == .notFound)
    }

    @Test("Endereço sem coordenada usa a geocodificação, mantendo o nome do link")
    func geocodes() async throws {
        let server = StubServer()
        let called = Mutex<[String]>([])
        let expected = MapResolution(place: PlaceInfo(latitude: 1, longitude: 2, name: "Rua", address: "Rua A, 1"))
        let found = await resolver(server) { text in
            called.withLock { $0.append(text) }
            return .found(expected)
        }.resolve(try snapshot("https://maps.apple.com/?address=Rua%20A&name=Casa"))
        #expect(called.withLock { $0 } == ["Rua A"])
        guard case .found(let place) = found else {
            Issue.record("esperava um lugar: \(found)")
            return
        }
        #expect(place.place.name == "Casa")
        #expect(place.place.address == "Rua A, 1")
    }

    @Test("place-id usa a consulta por identificador")
    func placeID() async throws {
        let server = StubServer()
        var resolver = resolver(server)
        let expected = MapResolution(place: PlaceInfo(latitude: 3, longitude: 4, name: "Ponto"))
        resolver.lookup = { id in id == "I123" ? .found(expected) : .notFound }
        let found = await resolver.resolve(try snapshot("https://maps.apple.com/place?place-id=I123"))
        #expect(found == .found(expected))
    }

    @Test("Sem dados suficientes não acha")
    func nothingToResolve() async throws {
        let server = StubServer()
        #expect(await resolver(server).resolve(try snapshot("https://maps.apple.com/")) == .notFound)
    }

    @Test("Resolução persistente em disco só vale para o Tempo; Mapas sempre resolve em RAM")
    func needsResolution() throws {
        let maps = AppLinkSnapshot(app: .maps, url: try #require(URL(string: "https://maps.apple.com/?q=Casa")), title: "Casa")
        #expect(!MapLinkResolver.needsResolution(maps, remoteAllowed: true, isReadOnly: false))
        let weather = AppLinkSnapshot(app: .weather, url: try #require(URL(string: "weather://?city=Casa")), title: "Casa")
        #expect(MapLinkResolver.needsResolution(weather, remoteAllowed: true, isReadOnly: false))
        #expect(!MapLinkResolver.needsResolution(weather, remoteAllowed: false, isReadOnly: false))
        #expect(!MapLinkResolver.needsResolution(weather, remoteAllowed: true, isReadOnly: true))
        var failed = weather
        failed.subtitle = MapLinkResolver.failureSubtitle
        #expect(!MapLinkResolver.needsResolution(failed, remoteAllowed: true, isReadOnly: false))
    }

    // MARK: Link curto: limites e recusas

    private func short(_ server: StubServer, _ path: String = "/p/abc") -> AppLinkSnapshot {
        AppLinkSnapshot(app: .maps, url: server.url(path), title: "Mapas")
    }

    private func redirect(_ server: StubServer, _ path: String, to location: String?) {
        server.respond(path, StubServer.Reply(status: 301, headers: location.map { ["Location": $0] } ?? [:]))
    }

    @Test("Teto de saltos: 1 pedido inicial e 3 redirecionamentos, depois desiste")
    func redirectCeiling() async throws {
        let server = StubServer()
        for index in 0..<8 { redirect(server, "/\(index)", to: server.url("/\(index + 1)").absoluteString) }
        #expect(await resolver(server).resolve(short(server, "/0")) == .notFound)
        #expect(server.requests.count == MapLinkResolver.maximumRedirects + 1)
    }

    @Test("Laço entre dois links curtos para no teto")
    func redirectLoop() async throws {
        let server = StubServer()
        redirect(server, "/a", to: server.url("/b").absoluteString)
        redirect(server, "/b", to: server.url("/a").absoluteString)
        #expect(await resolver(server).resolve(short(server, "/a")) == .notFound)
        #expect(server.requests.count == MapLinkResolver.maximumRedirects + 1)
    }

    @Test("Location em http é recusado")
    func httpLocation() async throws {
        let server = StubServer()
        redirect(server, "/p/abc", to: "http://maps.apple.com/place?coordinate=1,2")
        #expect(await resolver(server).resolve(short(server)) == .notFound)
    }

    @Test("Location relativo é resolvido contra o endereço atual")
    func relativeLocation() async throws {
        let server = StubServer()
        redirect(server, "/p/abc", to: "/final")
        server.respond("/final", status: 200)
        _ = await resolver(server).resolve(short(server))
        #expect(server.requestedPaths == ["/p/abc", "/final"])
    }

    @Test("3xx sem Location não acha")
    func redirectWithoutLocation() async throws {
        let server = StubServer()
        redirect(server, "/p/abc", to: nil)
        #expect(await resolver(server).resolve(short(server)) == .notFound)
        #expect(server.requests.count == 1)
    }

    @Test("Host de partida fora da lista permitida não faz pedido")
    func startHostRefused() async throws {
        let server = StubServer()
        var resolver = resolver(server)
        resolver.allowedHosts = ["maps.apple.com"]
        #expect(await resolver.resolve(short(server)) == .notFound)
        #expect(server.requests.isEmpty)
    }

    @Test("Endereço recusado pela política de rede não faz pedido")
    func addressPolicyRefused() async throws {
        let server = StubServer()
        var resolver = resolver(server)
        resolver.isAllowedAddress = { _ in false }
        #expect(await resolver.resolve(short(server)) == .notFound)
        #expect(server.requests.isEmpty)
    }

    @Test("Sem rede ou servidor fora do ar é passageiro, não definitivo")
    func transientFailures() async throws {
        let offline = StubServer()
        offline.respond("/p/abc", StubServer.Reply(failure: .notConnectedToInternet))
        #expect(await resolver(offline).resolve(short(offline)) == .unavailable)
        let broken = StubServer()
        broken.respond("/p/abc", status: 503)
        #expect(await resolver(broken).resolve(short(broken)) == .unavailable)
    }

    @Test("O delegado recusa o redirecionamento e pode ser chamado fora do ator principal")
    func noRedirectsDelegate() async throws {
        let url = try #require(URL(string: "https://maps.apple/p/abc"))
        let session = StubURLProtocol.session()
        let task = session.dataTask(with: url)
        let response = try #require(
            HTTPURLResponse(url: url, statusCode: 301, httpVersion: nil, headerFields: ["Location": "https://x.test/"]))
        let answered = await Task.detached { () -> Bool in
            await withCheckedContinuation { continuation in
                NoRedirects().urlSession(session, task: task, willPerformHTTPRedirection: response, newRequest: URLRequest(url: url)) {
                    continuation.resume(returning: $0 == nil)
                }
            }
        }.value
        #expect(answered)
    }

    @Test("Falha passageira só tenta de novo depois da espera")
    func retryThrottle() {
        let id = UUID()
        let start = Date()
        #expect(MapLinkResolver.shouldAttempt(itemID: id, now: start))
        #expect(!MapLinkResolver.shouldAttempt(itemID: id, now: start.addingTimeInterval(30)))
        #expect(MapLinkResolver.shouldAttempt(itemID: id, now: start.addingTimeInterval(MapLinkResolver.retryInterval + 1)))
        MapLinkResolver.forgetAttempt(itemID: id)
        #expect(MapLinkResolver.shouldAttempt(itemID: id, now: start.addingTimeInterval(61)))
    }
}
