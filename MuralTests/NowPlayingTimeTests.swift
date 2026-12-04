import Foundation
import Testing

@testable import Mural

@Suite("Formatação do tempo da faixa")
@MainActor
struct NowPlayingTimeTests {
    @Test("Tempos comuns: m:ss, h:mm:ss e negativo como zero")
    func regularTimes() {
        #expect(NowPlayingTime.format(0) == "0:00")
        #expect(NowPlayingTime.format(65.9) == "1:05")
        #expect(NowPlayingTime.format(3_725) == "1:02:05")
        #expect(NowPlayingTime.format(-3) == "0:00")
        #expect(NowPlayingTime.spoken(-3) == NowPlayingTime.spoken(0))
    }

    @Test("NaN, infinito e valor gigante (duração ainda desconhecida) não derrubam o app")
    func invalidTimes() {
        for time in [TimeInterval.nan, .infinity, -.infinity, 1e300, -1e300] {
            _ = NowPlayingTime.format(time)
            _ = NowPlayingTime.spoken(time)
        }
        #expect(NowPlayingTime.format(.nan) == "0:00")
        #expect(NowPlayingTime.format(.infinity) == "0:00")
        #expect(NowPlayingTime.format(-.infinity) == "0:00")
        #expect(NowPlayingTime.spoken(.nan) == NowPlayingTime.spoken(0))
        #expect(NowPlayingTime.spoken(.infinity) == NowPlayingTime.spoken(0))
    }
}
