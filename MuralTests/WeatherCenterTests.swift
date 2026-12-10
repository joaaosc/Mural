import AppKit
import CoreLocation
import Foundation
import MuralKit
import Observation
import Testing
import WeatherKit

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
        return (
            WeatherCenter(provider: fake, now: { clock.now }, loadImage: { _ in FakeWeather.fixturePNG }), fake, clock
        )
    }

    private let saoPaulo = PlaceInfo(latitude: -23.5505, longitude: -46.6333)
    private let markURL = URL(string: "https://example.invalid/dark.png")!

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
        #expect(await center.forecast(for: saoPaulo)?.attribution.serviceName == "Apple Weather")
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
        let (center, _, _) = make()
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

    @MainActor private final class SleepLog { var waits: [TimeInterval] = [] }

    @Test("Sem previsão, a renovação dobra a espera até 15 min: numa hora sem rede, 7 pedidos em vez de 60")
    func renewalBacksOff() async throws {
        let fake = FakeWeather()
        await fake.setFails(true)
        let clock = Clock()
        let log = SleepLog()
        let center = WeatherCenter(
            provider: fake, now: { clock.now }, loadImage: { _ in nil },
            sleep: { @MainActor duration in
                let seconds = Double(duration.components.seconds)
                log.waits.append(seconds)
                clock.now = clock.now.addingTimeInterval(seconds)
                if log.waits.reduce(0, +) >= 3_600 { try? await Task.sleep(for: .seconds(3_600)) }
            })
        center.watch(saoPaulo)
        let deadline = Date.now.addingTimeInterval(5)
        while log.waits.reduce(0, +) < 3_600, Date.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        center.unwatch(saoPaulo)
        #expect(await fake.calls == 7)
        #expect(Array(log.waits.prefix(6)) == [60, 120, 240, 480, 900, 900])
    }

    @Test("Atualizar recomeça a renovação do lugar: a espera volta a 1 min e a contagem de falhas zera")
    func refreshRestartsRenewal() async throws {
        let fake = FakeWeather()
        await fake.setFails(true)
        let clock = Clock()
        let log = SleepLog()
        let center = WeatherCenter(
            provider: fake, now: { clock.now }, loadImage: { _ in nil },
            sleep: { @MainActor duration in
                let seconds = Double(duration.components.seconds)
                log.waits.append(seconds)
                clock.now = clock.now.addingTimeInterval(seconds)
                if log.waits.count >= 4 { try? await Task.sleep(for: .seconds(3_600)) }
            })
        center.watch(saoPaulo)
        func waitFor(_ count: Int) async throws {
            let deadline = Date.now.addingTimeInterval(5)
            while log.waits.count < count, Date.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        }
        try await waitFor(4)
        #expect(log.waits == [60, 120, 240, 480])
        center.refresh(saoPaulo)
        try await waitFor(5)
        center.unwatch(saoPaulo)
        #expect(log.waits.count == 5)
        #expect(log.waits.last == 60)
        #expect(center.activeRenewalCount == 0)
    }

    @Test("Atualizar um lugar não mexe na contagem de atualizações dos outros; atualizar todos mexe em todos")
    func refreshCountIsPerPlace() {
        let (center, _, _) = make()
        let rio = PlaceInfo(latitude: -22.9, longitude: -43.2)
        center.refresh(saoPaulo)
        #expect(center.refreshCount(for: saoPaulo) == 1)
        #expect(center.refreshCount(for: rio) == 0)
        center.refresh(nil)
        #expect(center.refreshCount(for: saoPaulo) == 2)
        #expect(center.refreshCount(for: rio) == 1)
    }

    @Test("Espera da renovação: até a previsão vencer, no mínimo 1 min; sem previsão, recomeça em 1 min")
    func renewalWaitValues() {
        let now = Date.now
        #expect(WeatherCenter.renewalWait(expires: now.addingTimeInterval(3_600), failuresInARow: 0, now: now) == 3_600)
        #expect(WeatherCenter.renewalWait(expires: now.addingTimeInterval(5), failuresInARow: 0, now: now) == 60)
        #expect(WeatherCenter.renewalWait(expires: nil, failuresInARow: 1, now: now) == 60)
        #expect(WeatherCenter.renewalWait(expires: nil, failuresInARow: 10, now: now) == 900)
    }

    @Test("O link das fontes é o da previsão do lugar, não o da última previsão")
    func legalURLIsPerPlace() async {
        let center = WeatherCenter(provider: LegalByPlaceProvider(), loadImage: { _ in nil })
        let rio = PlaceInfo(latitude: -22.9, longitude: -43.2)
        let insecure = PlaceInfo(latitude: 10, longitude: 10)
        _ = await center.forecast(for: saoPaulo)
        _ = await center.forecast(for: rio)
        _ = await center.forecast(for: insecure)
        #expect(center.legalURL(for: saoPaulo)?.absoluteString == "https://example.invalid/sp")
        #expect(center.legalURL(for: rio)?.absoluteString == "https://example.invalid/rio")
        #expect(center.legalURL(for: nil) == nil)
        #expect(center.legalURL(for: insecure) == nil)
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
        #expect(
            WeatherFormat.status(place: place, subtitle: nil, remoteAllowed: true, failed: true, regionUnavailable: true)
                == .regionUnavailable)
        #expect(
            WeatherFormat.status(place: place, subtitle: nil, remoteAllowed: false, failed: true, regionUnavailable: true) == .blocked)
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

    @Test("Marca PNG válida permite guardar a previsão")
    func validMarkAllowsForecast() async {
        let (center, _, _) = make()
        #expect(NSImage(data: FakeWeather.fixturePNG) != nil)
        let forecast = await center.forecast(for: saoPaulo)
        #expect(forecast != nil)
        #expect(center.cached(for: saoPaulo) == forecast)
        #expect(center.cached(for: saoPaulo)?.attribution.serviceName == "Apple Weather")
    }

    @Test("Sem a marca a previsão continua valendo: o cartão mostra o nome do serviço em texto")
    func missingMarkKeepsForecast() async {
        let fake = FakeWeather()
        let center = WeatherCenter(provider: fake, loadImage: { _ in nil })

        let forecast = await center.forecast(for: saoPaulo)
        #expect(forecast != nil)
        #expect(center.cached(for: saoPaulo) == forecast)
        #expect(!center.failed(for: saoPaulo))
        #expect(center.cached(for: saoPaulo)?.attribution.serviceName == "Apple Weather")
        #expect(await center.mark(at: markURL) == nil)
        #expect(await fake.calls == 1)
    }

    @Test("Marca inválida também não derruba a previsão")
    func invalidMarkKeepsForecast() async {
        let fake = FakeWeather()
        let center = WeatherCenter(provider: fake, loadImage: { _ in Data("not an image".utf8) })

        #expect(await center.forecast(for: saoPaulo) != nil)
        #expect(center.cached(for: saoPaulo) != nil)
        #expect(!center.failed(for: saoPaulo))
        #expect(await center.mark(at: markURL) == nil)
    }

    @Test("Atualizar esquece a falha da marca: a próxima tentativa não espera os 60 s")
    func refreshClearsMarkFailure() async {
        final class Counter: @unchecked Sendable { var calls = 0 }
        let counter = Counter()
        let center = WeatherCenter(
            provider: FakeWeather(),
            loadImage: { _ in
                counter.calls += 1
                return nil
            })
        #expect(await center.mark(at: markURL) == nil)
        #expect(await center.mark(at: markURL) == nil)
        #expect(counter.calls == 1, "a falha fica lembrada")
        center.refresh(saoPaulo)
        #expect(await center.mark(at: markURL) == nil)
        #expect(counter.calls == 2, "atualizar tenta a marca na hora")
        center.refresh(nil)
        #expect(await center.mark(at: markURL) == nil)
        #expect(counter.calls == 3, "atualizar sem lugar também")
    }

    @Test("Pedidos iguais coalescem enquanto a previsão está em voo")
    func coalesceWhileForecastIsInFlight() async {
        let provider = SuspendedProvider()
        let center = WeatherCenter(provider: provider)
        let first = Task { await center.forecast(for: saoPaulo) }
        await provider.waitUntilCalled()

        #expect(provider.calls == 1)
        #expect(center.cached(for: saoPaulo) == nil)
        let second = Task.immediate { @MainActor in await center.forecast(for: saoPaulo) }
        provider.resume()

        let results = await (first.value, second.value)
        #expect(results.0 != nil && results.1 != nil)
        #expect(provider.calls == 1)
    }

    @Test("Atualizar durante a busca invalida o resultado antigo e seus interessados")
    func refreshWhileFetchingRejectsOldForecast() async {
        let provider = SuspendedProvider()
        let center = WeatherCenter(provider: provider)
        let first = Task { await center.forecast(for: saoPaulo) }
        await provider.waitUntilCalled()
        let joined = Task.immediate { @MainActor in await center.forecast(for: saoPaulo) }

        center.refresh(saoPaulo)
        provider.setFails(true)
        #expect(await center.forecast(for: saoPaulo) == nil)
        #expect(provider.calls == 2)
        provider.resume()

        let results = await (first.value, joined.value)
        #expect(results.0 == nil && results.1 == nil)
        #expect(center.cached(for: saoPaulo) == nil)
        #expect(center.failed(for: saoPaulo), "o resultado antigo não apaga a falha da nova busca")
    }

    @Test("Atualizar outro lugar preserva a previsão pendente")
    func refreshingAnotherPlacePreservesPendingForecast() async {
        let provider = SuspendedProvider()
        let center = WeatherCenter(provider: provider)
        let pending = Task { await center.forecast(for: saoPaulo) }
        await provider.waitUntilCalled()

        center.refresh(PlaceInfo(latitude: -22.9, longitude: -43.2))
        provider.resume()

        #expect(await pending.value != nil)
        #expect(center.cached(for: saoPaulo) != nil)
        #expect(provider.calls == 1)
    }

    @Test("Uma marca lenta não segura a previsão")
    func slowMarkDoesNotHoldForecast() async {
        let loader = SuspendedImageLoader()
        let center = WeatherCenter(provider: FakeWeather(), loadImage: { url in await loader.load(url) })
        let markTask = Task { await center.mark(at: markURL) }
        await loader.waitUntilCalled()

        #expect(await center.forecast(for: saoPaulo) != nil)
        #expect(center.cached(for: saoPaulo) != nil)
        await loader.resume(with: FakeWeather.fixturePNG)
        #expect(await markTask.value != nil)
    }

    @Test("A marca de teste libera chamadas pendentes e posteriores sem perder continuações")
    func imageLoaderReleasesEveryRequest() async {
        let loader = SuspendedImageLoader()
        let url = URL(string: "https://example.invalid/mark.png")!
        async let first = loader.load(url)
        async let second = loader.load(url)
        await loader.waitUntilCalled()
        await loader.waitUntilCalled()
        await loader.resume(with: FakeWeather.fixturePNG)

        let results = await (first, second)
        #expect(results.0 == FakeWeather.fixturePNG && results.1 == FakeWeather.fixturePNG)
        #expect(await loader.load(url) == FakeWeather.fixturePNG)
        #expect(await loader.calls == 3)
    }

    @Test("Região sem cobertura marca failureReason próprio, mostra texto dedicado e para a renovação automática")
    func regionUnavailableStopsAutomaticRenewal() async throws {
        let fake = FakeWeather()
        await fake.setRegionUnavailable(true)
        let log = SleepLog()
        let center = WeatherCenter(
            provider: fake, loadImage: { _ in nil },
            sleep: { @MainActor duration in
                log.waits.append(Double(duration.components.seconds))
                do { try await Task.sleep(for: .seconds(3_600)) } catch { return }
            })

        center.watch(saoPaulo)
        let deadline = Date.now.addingTimeInterval(5)
        while center.failureReason(for: saoPaulo) != .regionUnavailable, Date.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(center.failureReason(for: saoPaulo) == .regionUnavailable)
        #expect(center.failed(for: saoPaulo))
        #expect(WeatherStatus.regionUnavailable.text == "Indisponível nesta região")
        #expect(WeatherFormat.spoken(.regionUnavailable, city: "São Paulo") == "Previsão do tempo em São Paulo: indisponível nesta região")
        // A renovação sai sem agendar esperas periódicas; "Atualizar" volta a tentar uma vez.
        let stopDeadline = Date.now.addingTimeInterval(5)
        while center.activeRenewalCount > 0, Date.now < stopDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(center.activeRenewalCount == 0)
        #expect(log.waits.isEmpty)
        #expect(await fake.calls == 1)

        await fake.setRegionUnavailable(false)
        center.refresh(saoPaulo)
        let reloadDeadline = Date.now.addingTimeInterval(5)
        while center.cached(for: saoPaulo) == nil, Date.now < reloadDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(center.cached(for: saoPaulo) != nil)
        #expect(center.failureReason(for: saoPaulo) == nil)
        center.unwatch(saoPaulo)
    }

    @Test("Classificação regional do WeatherKit não confunde rede nem permissão com região sem cobertura")
    func weatherKitRegionClassification() {
        #expect(
            WeatherKitService.isRegionUnavailable(
                error: WeatherError.unknown, minuteAvailability: .unsupported, alertAvailability: .unsupported))
        #expect(
            !WeatherKitService.isRegionUnavailable(
                error: WeatherError.unknown, minuteAvailability: .available, alertAvailability: .unsupported))
        #expect(
            !WeatherKitService.isRegionUnavailable(
                error: WeatherError.permissionDenied, minuteAvailability: .unsupported, alertAvailability: .unsupported))
        #expect(
            !WeatherKitService.isRegionUnavailable(
                error: URLError(.notConnectedToInternet), minuteAvailability: .unsupported, alertAvailability: .unsupported))
        #expect(
            !WeatherKitService.isRegionUnavailable(
                error: CancellationError(), minuteAvailability: .unsupported, alertAvailability: .unsupported))
    }
}

/// Previsão que fica em voo até `resume()`: dá tempo de atualizar o lugar enquanto a busca ainda não voltou. Depois de
/// `setFails(true)` as buscas novas falham na hora. Vive no ator principal, como o resto do teste e o protocolo.
@MainActor
private final class SuspendedProvider: WeatherProviding {
    private let fake = FakeWeather()
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var isReleased = false
    private var fails = false
    private let started: AsyncStream<Void>
    private let startSignal: AsyncStream<Void>.Continuation
    private(set) var calls = 0

    init() {
        let signal = AsyncStream<Void>.makeStream()
        started = signal.stream
        startSignal = signal.continuation
    }

    func setFails(_ value: Bool) { fails = value }

    func forecast(for location: CLLocation) async throws -> WeatherCardData {
        calls += 1
        startSignal.yield(())
        if fails { throw FakeWeather.Failure() }
        if !isReleased { await withCheckedContinuation { continuations.append($0) } }
        return try await fake.forecast(for: location)
    }

    func waitUntilCalled() async {
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
    }

    func resume() {
        isReleased = true
        let waiting = continuations
        continuations.removeAll()
        for continuation in waiting { continuation.resume() }
    }
}

private actor SuspendedImageLoader {
    private var continuations: [CheckedContinuation<Data?, Never>] = []
    private var releasedData: Data?
    private let started: AsyncStream<Void>
    private let startSignal: AsyncStream<Void>.Continuation
    private(set) var calls = 0

    init() {
        let signal = AsyncStream<Void>.makeStream()
        started = signal.stream
        startSignal = signal.continuation
    }

    func load(_ url: URL) async -> Data? {
        calls += 1
        startSignal.yield(())
        if let releasedData { return releasedData }
        return await withCheckedContinuation { continuations.append($0) }
    }

    func waitUntilCalled() async {
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
    }

    func resume(with data: Data) {
        releasedData = data
        let waiting = continuations
        continuations.removeAll()
        for continuation in waiting { continuation.resume(returning: data) }
    }
}

/// Devolve um link das fontes diferente por lugar, decidido pela latitude.
private struct LegalByPlaceProvider: WeatherProviding {
    func forecast(for location: CLLocation) async throws -> WeatherCardData {
        var data = try await FakeWeather().forecast(for: location)
        let url =
            location.coordinate.latitude == 10
            ? "http://example.invalid/insecure"
            : (location.coordinate.latitude < -23 ? "https://example.invalid/sp" : "https://example.invalid/rio")
        data.attribution.legalURL = URL(string: url)!
        return data
    }
}
