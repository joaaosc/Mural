import Testing
import WeatherKit

@testable import Mural

@Suite("Degradês do Tempo")
@MainActor
struct WeatherSymbolStyleTests {
    @Test("Toda paleta dá contraste de texto branco de pelo menos 4,5")
    func contrast() {
        for kind in WeatherKind.allCases {
            for daylight in [true, false] {
                let stops = WeatherSymbolStyle.stops(kind, isDaylight: daylight)
                #expect(WeatherSymbolStyle.whiteContrast(stops.top) >= 4.5, "\(kind) \(daylight) topo")
                #expect(WeatherSymbolStyle.whiteContrast(stops.bottom) >= 4.5, "\(kind) \(daylight) pé")
            }
        }
    }

    @Test("Toda condição do WeatherKit tem um tipo")
    func everyCondition() {
        for condition in WeatherCondition.allCases { _ = WeatherKind(condition) }
        #expect(!WeatherCondition.allCases.isEmpty)
    }

    @Test("Nome de símbolo vindo da rede: só forma válida e conhecida; senão nuvem")
    func safeSymbol() {
        #expect(WeatherSymbolStyle.safeSymbolName("cloud.sun.fill") == "cloud.sun.fill")
        for bad in ["", "Cloud.Sun", "a b", "../x", String(repeating: "a", count: 65), "simbolo.que.nao.existe.mesmo"] {
            #expect(WeatherSymbolStyle.safeSymbolName(bad) == "cloud.fill", "\(bad)")
        }
    }
}
