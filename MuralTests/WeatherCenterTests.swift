import CoreLocation
import Foundation
import MuralKit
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

    @Test("Pedidos simultâneos viram um só")
    func coalesce() async {
        let (center, fake, _) = make()
        async let a = center.forecast(for: saoPaulo)
        async let b = center.forecast(for: saoPaulo)
        _ = await (a, b)
        #expect(await fake.calls == 1)
    }
}
