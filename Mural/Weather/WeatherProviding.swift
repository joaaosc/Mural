import CoreLocation
import Foundation

/// O tipo de tempo, para escolher o degradê do cartão. Um caso por paleta.
enum WeatherKind: String, CaseIterable, Sendable {
    case clear, cloudy, rain, snow, storm, mist
}

/// O que a Apple exige mostrar junto da previsão: a marca, o link das fontes e o nome do serviço.
struct WeatherAttributionData: Equatable, Sendable {
    var markLightURL: URL
    var markDarkURL: URL
    var legalURL: URL
    var serviceName: String
}

/// A previsão de um lugar, no que o cartão mostra. Não é gravada no mural: a previsão é buscada ao vivo e guardada só em memória.
struct WeatherCardData: Equatable, Sendable {
    /// Descrição já localizada ("Parcialmente nublado").
    var condition: String
    var kind: WeatherKind
    var symbolName: String
    var temperature: Measurement<UnitTemperature>
    var high: Measurement<UnitTemperature>
    var low: Measurement<UnitTemperature>
    var isDaylight: Bool
    var attribution: WeatherAttributionData
    /// Até quando a previsão vale (`WeatherMetadata.expirationDate`).
    var expires: Date
}

/// Ponte com a previsão do tempo. Há uma versão real (WeatherKit) e uma falsa para testes.
protocol WeatherProviding: Sendable {
    func forecast(for location: CLLocation) async throws -> WeatherCardData
}

enum WeatherFormat {
    /// "23°", na escala do Mac (Fahrenheit nos Estados Unidos).
    static func degrees(_ value: Measurement<UnitTemperature>, fahrenheit: Bool = Locale.current.measurementSystem == .us) -> String {
        "\(rounded(value, fahrenheit: fahrenheit))°"
    }

    static func rounded(_ value: Measurement<UnitTemperature>, fahrenheit: Bool) -> Int {
        Int(value.converted(to: fahrenheit ? .fahrenheit : .celsius).value.rounded())
    }

    /// O que a voz lê no cartão.
    static func spoken(
        _ data: WeatherCardData, city: String, fahrenheit: Bool = Locale.current.measurementSystem == .us
    ) -> String {
        let now = rounded(data.temperature, fahrenheit: fahrenheit)
        let high = rounded(data.high, fahrenheit: fahrenheit)
        let low = rounded(data.low, fahrenheit: fahrenheit)
        return "Previsão do tempo em \(city): \(now) graus, \(data.condition.lowercased()), máxima \(high), mínima \(low)"
    }

    static func unavailable(city: String) -> String { "Previsão do tempo em \(city): indisponível" }
}
