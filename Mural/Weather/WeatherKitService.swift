import CoreLocation
import Foundation
import WeatherKit

/// A previsão real, pelo WeatherKit. Precisa da capability WeatherKit no App ID: sem ela o serviço lança `permissionDenied` e o
/// cartão mostra "Previsão indisponível". Se o serviço responder sem dados diários ou indicar região sem suporte após falha que não
/// seja de rede nem de permissão, o erro vira `WeatherFetchError.regionUnavailable`.
struct WeatherKitService: WeatherProviding {
    func forecast(for location: CLLocation) async throws -> WeatherCardData {
        let current: CurrentWeather
        let daily: Forecast<DayWeather>
        do {
            (current, daily) = try await WeatherService.shared.weather(for: location, including: .current, .daily)
        } catch {
            // Só consulta `.availability` quando a falha não é cancelamento, rede nem falta de capability: evita culpar a região
            // quando o Mac está sem internet e evita chamadas extras no caminho normal.
            if Self.shouldCheckAvailability(after: error),
                let availability = try? await WeatherService.shared.weather(for: location, including: .availability),
                Self.isRegionUnavailable(
                    error: error, minuteAvailability: availability.minuteAvailability,
                    alertAvailability: availability.alertAvailability)
            {
                throw WeatherFetchError.regionUnavailable
            }
            throw error
        }
        guard let today = daily.first else { throw WeatherFetchError.regionUnavailable }
        let attribution = try await AttributionStore.shared.value()
        return WeatherCardData(
            condition: current.condition.description,
            kind: WeatherKind(current.condition),
            symbolName: current.symbolName,
            temperature: current.temperature,
            high: today.highTemperature,
            low: today.lowTemperature,
            isDaylight: current.isDaylight,
            attribution: attribution,
            expires: current.metadata.expirationDate)
    }

    static func shouldCheckAvailability(after error: any Error) -> Bool {
        if error is CancellationError || error is URLError { return false }
        if let weatherError = error as? WeatherError, weatherError == .permissionDenied { return false }
        return true
    }

    /// Confirma região sem cobertura quando o pedido principal já falhou (sem ser rede/permissão) e o serviço respondeu que os
    /// conjuntos consultáveis em `WeatherAvailability` não têm suporte no local.
    static func isRegionUnavailable(
        error: any Error, minuteAvailability: WeatherAvailability.AvailabilityKind?,
        alertAvailability: WeatherAvailability.AvailabilityKind?
    ) -> Bool {
        guard shouldCheckAvailability(after: error) else { return false }
        return minuteAvailability == .unsupported && alertAvailability == .unsupported
    }
}

/// A atribuição vale para o serviço todo: busca uma vez só. O ator é reentrante, então a busca em voo fica guardada: dois
/// pedidos simultâneos esperam a mesma `Task`.
private actor AttributionStore {
    static let shared = AttributionStore()
    private var cached: WeatherAttributionData?
    private var loading: Task<WeatherAttributionData, any Error>?

    func value() async throws -> WeatherAttributionData {
        if let cached { return cached }
        if let loading { return try await loading.value }
        let task = Task {
            let attribution = try await WeatherService.shared.attribution
            return WeatherAttributionData(
                markLightURL: attribution.combinedMarkLightURL, markDarkURL: attribution.combinedMarkDarkURL,
                legalURL: attribution.legalPageURL, serviceName: attribution.serviceName)
        }
        loading = task
        defer { loading = nil }
        let value = try await task.value
        cached = value
        return value
    }
}

extension WeatherKind {
    init(_ condition: WeatherCondition) {
        switch condition {
        case .clear, .mostlyClear, .hot, .sunShowers, .sunFlurries, .partlyCloudy: self = .clear
        case .cloudy, .mostlyCloudy, .breezy, .windy: self = .cloudy
        case .drizzle, .rain, .heavyRain, .freezingDrizzle, .freezingRain, .sleet, .hail, .wintryMix: self = .rain
        case .snow, .heavySnow, .flurries, .blizzard, .blowingSnow, .frigid: self = .snow
        case .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms, .tropicalStorm, .hurricane: self = .storm
        case .foggy, .haze, .smoky, .blowingDust: self = .mist
        @unknown default: self = .cloudy
        }
    }
}
