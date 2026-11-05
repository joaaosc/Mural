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

    private func resolver(_ server: StubServer, geocode: @escaping @Sendable (String) async -> MapResolution? = { _ in nil })
        -> MapLinkResolver
    {
        var resolver = MapLinkResolver()
        resolver.shortLinkHosts = [server.host]
        resolver.allowedHosts = [server.host, "maps.apple.com"]
        resolver.isAllowedAddress = { _ in true }
        resolver.session = StubURLProtocol.session()
        resolver.geocode = geocode
        resolver.lookup = { _ in nil }
        return resolver
    }

    @Test("Link com coordenadas não faz rede nem consulta")
    func coordinateInLink() async throws {
        let server = StubServer()
        let found = await resolver(server) { _ in
            Issue.record("não devia geocodificar")
            return nil
        }
        .resolve(try snapshot("https://maps.apple.com/place?coordinate=-23.5,-46.6&name=Centro"))
        #expect(found?.place.latitude == -23.5)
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
        #expect(found?.place.name == "Centro")
        #expect(server.requestedPaths == ["/p/abc"])
    }

    @Test("Redirecionamento para host fora da lista é recusado")
    func foreignRedirect() async throws {
        let server = StubServer()
        server.respond("/p/abc", StubServer.Reply(status: 301, headers: ["Location": "https://evil.example.com/place?coordinate=1,2"]))
        let short = AppLinkSnapshot(app: .maps, url: server.url("/p/abc"), title: "Mapas")
        #expect(await resolver(server).resolve(short) == nil)
    }

    @Test("Endereço sem coordenada usa a geocodificação, mantendo o nome do link")
    func geocodes() async throws {
        let server = StubServer()
        let called = Mutex<[String]>([])
        let expected = MapResolution(place: PlaceInfo(latitude: 1, longitude: 2, name: "Rua", address: "Rua A, 1"))
        let found = await resolver(server) { text in
            called.withLock { $0.append(text) }
            return expected
        }.resolve(try snapshot("https://maps.apple.com/?address=Rua%20A&name=Casa"))
        #expect(called.withLock { $0 } == ["Rua A"])
        #expect(found?.place.name == "Casa")
        #expect(found?.place.address == "Rua A, 1")
    }

    @Test("place-id usa a consulta por identificador")
    func placeID() async throws {
        let server = StubServer()
        var resolver = resolver(server)
        let expected = MapResolution(place: PlaceInfo(latitude: 3, longitude: 4, name: "Ponto"))
        resolver.lookup = { id in id == "I123" ? expected : nil }
        let found = await resolver.resolve(try snapshot("https://maps.apple.com/place?place-id=I123"))
        #expect(found == expected)
    }

    @Test("Sem dados suficientes devolve nil")
    func nothingToResolve() async throws {
        let server = StubServer()
        #expect(await resolver(server).resolve(try snapshot("https://maps.apple.com/")) == nil)
    }

    @Test("Falha gravada não é tentada de novo; sem permissão ou em mural só leitura também não")
    func needsResolution() throws {
        let fresh = AppLinkSnapshot(app: .maps, url: try #require(URL(string: "https://maps.apple.com/?q=Casa")), title: "Casa")
        #expect(MapLinkResolver.needsResolution(fresh, remoteAllowed: true, isReadOnly: false))
        #expect(!MapLinkResolver.needsResolution(fresh, remoteAllowed: false, isReadOnly: false))
        #expect(!MapLinkResolver.needsResolution(fresh, remoteAllowed: true, isReadOnly: true))
        var failed = fresh
        failed.subtitle = MapLinkResolver.failureSubtitle
        #expect(!MapLinkResolver.needsResolution(failed, remoteAllowed: true, isReadOnly: false))
    }
}
