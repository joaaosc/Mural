#if DEBUG || MURAL_TEST_SUPPORT
import CoreLocation
import Foundation

/// Previsão determinística para os testes: "Parcialmente nublado", 23°, máxima 27° e mínima 18°, e a contagem de pedidos.
actor FakeWeather: WeatherProviding {
    struct Failure: Error {}

    /// Imagem determinística para a previsão falsa e os testes; não representa a marca oficial.
    nonisolated static let fixturePNG = Data(
        base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYGD4DwABBAEAX+XDSwAAAABJRU5ErkJggg==")!

    private(set) var calls = 0
    private(set) var locations: [CLLocation] = []
    var fails = false
    var failureError: (any Error)?
    var validFor: TimeInterval = 3_600

    func setFails(_ value: Bool) { fails = value }
    func setFailureError(_ error: (any Error)?) { failureError = error }

    func forecast(for location: CLLocation) async throws -> WeatherCardData {
        calls += 1
        locations.append(location)
        if let failureError { throw failureError }
        if fails { throw Failure() }
        return WeatherCardData(
            condition: "Parcialmente nublado", kind: .clear, symbolName: "cloud.sun.fill",
            temperature: Measurement(value: 23, unit: .celsius), high: Measurement(value: 27, unit: .celsius),
            low: Measurement(value: 18, unit: .celsius), isDaylight: true,
            attribution: WeatherAttributionData(
                markLightURL: URL(string: "https://example.invalid/light.png")!,
                markDarkURL: URL(string: "https://example.invalid/dark.png")!,
                legalURL: URL(string: "https://example.invalid/legal")!, serviceName: "Apple Weather"),
            expires: Date.now.addingTimeInterval(validFor))
    }
}
#endif
