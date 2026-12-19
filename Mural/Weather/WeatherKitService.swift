import CoreLocation
import Foundation
import WeatherKit

/// A previsão real, pelo WeatherKit. Precisa da capability WeatherKit no App ID: sem ela o serviço lança `permissionDenied` e o
/// cartão mostra "Previsão indisponível". `WeatherAvailability` cobre apenas previsão minuto a minuto e alertas (não `.current` nem
/// `.daily`, que a Apple documenta como globais), portanto falhas aqui não são reclassificadas como falta de cobertura regional.
struct WeatherKitService: WeatherProviding {
    func forecast(for location: CLLocation) async throws -> WeatherCardData {
        let (current, daily) = try await WeatherService.shared.weather(for: location, including: .current, .daily)
        guard let today = daily.first else { throw URLError(.cannotParseResponse) }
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
            expires: min(current.metadata.expirationDate, daily.metadata.expirationDate))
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
            let data = WeatherAttributionData(
                markLightURL: attribution.combinedMarkLightURL, markDarkURL: attribution.combinedMarkDarkURL,
                legalURL: attribution.legalPageURL, serviceName: attribution.serviceName)
            // Uma falha de atribuição não deve envenenar o cache nas tentativas seguintes.
            guard data.httpsLegalURL != nil else { throw URLError(.badURL) }
            return data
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
