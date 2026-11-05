import CoreLocation
import Foundation
import MuralKit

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

    static func unavailable(city: String) -> String { spoken(.unavailable, city: city) }

    static func spoken(_ status: WeatherStatus, city: String) -> String {
        "Previsão do tempo em \(city): \(status.spokenText)"
    }

    /// Por que o cartão não tem previsão: o lugar ainda não existe, a rede está proibida, a busca falhou ou ainda não voltou.
    static func status(place: PlaceInfo?, subtitle: String?, remoteAllowed: Bool, failed: Bool) -> WeatherStatus {
        guard let place, place.hasValidCoordinates else {
            if subtitle == MapLinkResolver.failureSubtitle { return .noLocation }
            if !remoteAllowed { return .blocked }
            return failed ? .unavailable : .loading
        }
        if !remoteAllowed { return .blocked }
        return failed ? .unavailable : .loading
    }
}

/// O que o cartão do Tempo diz enquanto não tem previsão. Quatro estados, para a pessoa saber se espera, se libera ou se falhou.
enum WeatherStatus: Equatable {
    /// Sem previsão ainda, com a busca viva.
    case loading
    /// O mural não pode buscar na internet (mural importado, sem permissão).
    case blocked
    /// O lugar não foi achado.
    case noLocation
    /// A busca falhou; o cartão tenta de novo sozinho.
    case unavailable

    var text: String {
        switch self {
        case .loading: "Carregando previsão…"
        case .blocked: "Permita buscas na internet"
        case .noLocation: "Sem localização"
        case .unavailable: "Previsão indisponível"
        }
    }

    var spokenText: String {
        switch self {
        case .loading: "carregando"
        case .blocked: "permita buscas na internet"
        case .noLocation: "sem localização"
        case .unavailable: "indisponível"
        }
    }
}
