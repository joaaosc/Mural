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

    nonisolated var httpsLegalURL: URL? {
        guard legalURL.scheme?.lowercased() == "https", let host = legalURL.host(), !host.isEmpty,
            legalURL.user == nil, legalURL.password == nil
        else { return nil }
        return legalURL
    }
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
        String(localized: "\(rounded(value, fahrenheit: fahrenheit))°", comment: "Temperatura arredondada, em graus")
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
        return String(
            localized: "Previsão do tempo em \(city): \(now) graus, \(data.condition.lowercased()), máxima \(high), mínima \(low)",
            comment:
                "Fala da previsão do tempo. Valores: nome da cidade, temperatura atual em graus, condição do tempo em minúsculas, máxima e mínima em graus."
        )
    }

    static func unavailable(city: String) -> String { spoken(.unavailable, city: city) }

    static func spoken(_ status: WeatherStatus, city: String) -> String {
        switch status {
        case .loading:
            String(localized: "Previsão do tempo em \(city): carregando", comment: "Fala do cartão do tempo; valor: nome da cidade")
        case .blocked:
            String(
                localized: "Previsão do tempo em \(city): permita buscas na internet",
                comment: "Fala do cartão do tempo; valor: nome da cidade")
        case .noLocation:
            String(localized: "Previsão do tempo em \(city): sem localização", comment: "Fala do cartão do tempo; valor: nome da cidade")
        case .unavailable:
            String(localized: "Previsão do tempo em \(city): indisponível", comment: "Fala do cartão do tempo; valor: nome da cidade")
        }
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
        case .loading: String(localized: "Carregando previsão…", comment: "Estado breve do cartão do tempo")
        case .blocked: String(localized: "Permita buscas na internet", comment: "Estado do cartão do tempo bloqueado para conteúdo da web")
        case .noLocation: String(localized: "Sem localização", comment: "Estado do cartão do tempo sem localização")
        case .unavailable: String(localized: "Previsão indisponível", comment: "Estado do cartão do tempo após falha")
        }
    }
}
