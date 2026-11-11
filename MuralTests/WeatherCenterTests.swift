import CoreLocation
import Foundation
import MuralKit
import Observation
import Testing

@testable import Mural

@Suite("Cache da previsão do tempo")
@MainActor
struct WeatherCenterTests {
    private final class Clock: @unchecked Sendable {
        var now = Date.now
    }

    private func make() -> (WeatherCenter, FakeWeather, Clock) {
        let fake = FakeWeather()
        let clock = Clock()
        return (WeatherCenter(provider: fake, now: { clock.now }), fake, clock)
    }

    private let saoPaulo = PlaceInfo(latitude: -23.5505, longitude: -46.6333)

    @Test("Vale até expirar; depois busca de novo")
    func validity() async {
        let (center, fake, clock) = make()
        #expect(await center.forecast(for: saoPaulo)?.condition == "Parcialmente nublado")
        _ = await center.forecast(for: saoPaulo)
        #expect(await fake.calls == 1)
        clock.now = clock.now.addingTimeInterval(2 * 3_600)
        _ = await center.forecast(for: saoPaulo)
        #expect(await fake.calls == 2)
    }

    @Test("Coordenadas próximas dividem o cache")
    func nearby() async {
        let (center, fake, _) = make()
        _ = await center.forecast(for: saoPaulo)
        _ = await center.forecast(for: PlaceInfo(latitude: -23.5549, longitude: -46.6301))
        #expect(await fake.calls == 1)
        _ = await center.forecast(for: PlaceInfo(latitude: -22.9, longitude: -43.2))
        #expect(await fake.calls == 2)
    }

    @Test("Erro devolve nil e não repete antes de 10 segundos")
    func failure() async {
        let (center, fake, clock) = make()
        await fake.setFails(true)
        #expect(await center.forecast(for: saoPaulo) == nil)
        #expect(await center.forecast(for: saoPaulo) == nil)
        #expect(await fake.calls == 1)
        clock.now = clock.now.addingTimeInterval(11)
        #expect(await center.forecast(for: saoPaulo) == nil)
        #expect(await fake.calls == 2)
    }

    @Test("Coordenada inválida não chama o serviço")
    func invalidCoordinates() async {
        let (center, fake, _) = make()
        #expect(await center.forecast(for: PlaceInfo(latitude: 91, longitude: 0)) == nil)
        #expect(await center.forecast(for: PlaceInfo(latitude: .nan, longitude: 0)) == nil)
        #expect(await fake.calls == 0)
    }

    @Test("Falha aparece em failed e some com refresh; valor vencido não volta em erro")
    func failedState() async {
        let (center, fake, clock) = make()
        _ = await center.forecast(for: saoPaulo)
        clock.now = clock.now.addingTimeInterval(2 * 3_600)
        await fake.setFails(true)
        #expect(await center.forecast(for: saoPaulo) == nil, "não devolve a previsão vencida")
        #expect(center.failed(for: saoPaulo))
        center.refresh(saoPaulo)
        #expect(!center.failed(for: saoPaulo))
        await fake.setFails(false)
        #expect(await center.forecast(for: saoPaulo) != nil)
        #expect(center.attribution?.serviceName == "Apple Weather")
    }

    @Test("Previsão de outro lugar não reavalia quem leu o cache deste")
    func otherPlaceDoesNotInvalidate() async {
        let (center, _, _) = make()
        let rio = PlaceInfo(latitude: -22.9, longitude: -43.2)
        final class Flag: @unchecked Sendable { var fired = false }
        let flag = Flag()
        withObservationTracking {
            _ = center.cached(for: saoPaulo)
            _ = center.failed(for: saoPaulo)
        } onChange: {
            flag.fired = true
        }
        _ = await center.forecast(for: rio)
        #expect(!flag.fired)
        _ = await center.forecast(for: saoPaulo)
        #expect(flag.fired)
    }

    @Test("Uma renovação por lugar, que para quando o último cartão do lugar sai")
    func renewalIsPerPlace() async {
        let (center, fake, _) = make()
        let rio = PlaceInfo(latitude: -22.9, longitude: -43.2)
        center.watch(saoPaulo)
        center.watch(saoPaulo)
        center.watch(rio)
        #expect(center.activeRenewalCount == 2)
        center.unwatch(saoPaulo)
        #expect(center.activeRenewalCount == 2)
        center.unwatch(saoPaulo)
        #expect(center.activeRenewalCount == 1)
        center.unwatch(rio)
        #expect(center.activeRenewalCount == 0)
    }

    @Test("Marca: uma busca por endereço, falha lembrada por 60 s e imagem inválida não é guardada")
    func mark() async throws {
        final class Counter: @unchecked Sendable { var calls = 0 }
        let counter = Counter()
        let clock = Clock()
        let center = WeatherCenter(
            provider: FakeWeather(), now: { clock.now },
            loadImage: { _ in
                counter.calls += 1
                return Data("não é imagem".utf8)
            })
        let url = try #require(URL(string: "https://example.invalid/mark.png"))
        async let a = center.mark(at: url)
        async let b = center.mark(at: url)
        let results = await (a, b)
        #expect(results.0 == nil && results.1 == nil)
        #expect(counter.calls == 1, "pedidos simultâneos dividem a busca")
        _ = await center.mark(at: url)
        #expect(counter.calls == 1, "falha lembrada")
        clock.now = clock.now.addingTimeInterval(61)
        _ = await center.mark(at: url)
        #expect(counter.calls == 2)
    }

    @Test("Estados do cartão do Tempo")
    func statuses() {
        let place = saoPaulo
        let failure = MapLinkResolver.failureSubtitle
        #expect(WeatherFormat.status(place: place, subtitle: nil, remoteAllowed: true, failed: false) == .loading)
        #expect(WeatherFormat.status(place: place, subtitle: nil, remoteAllowed: true, failed: true) == .unavailable)
        #expect(WeatherFormat.status(place: place, subtitle: nil, remoteAllowed: false, failed: false) == .blocked)
        #expect(WeatherFormat.status(place: nil, subtitle: failure, remoteAllowed: true, failed: false) == .noLocation)
        #expect(WeatherFormat.status(place: nil, subtitle: nil, remoteAllowed: true, failed: false) == .loading)
        #expect(WeatherFormat.status(place: nil, subtitle: nil, remoteAllowed: false, failed: false) == .blocked)
    }

    @Test("Pedidos simultâneos viram um só")
    func coalesce() async {
        let (center, fake, _) = make()
        async let a = center.forecast(for: saoPaulo)
        async let b = center.forecast(for: saoPaulo)
        _ = await (a, b)
        #expect(await fake.calls == 1)
    }
}
