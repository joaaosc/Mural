import Foundation
import Testing

@testable import Mural

@Suite("Momentos dos cartões")
@MainActor
struct CardMomentsTests {
    @Test("No máximo 12 cartões por vez, e um momento novo no mesmo cartão toca de novo")
    func capAndReplay() throws {
        let moments = CardMoments()
        let ids = (0..<20).map { _ in UUID() }
        moments.start(.arrival, for: ids)
        #expect(moments.latest.count == CardMoments.maximumAtOnce)

        let before = try #require(moments.latest[ids[0]])
        moments.start(.snap, for: [ids[0]])
        let after = try #require(moments.latest[ids[0]])
        #expect(after.kind == .snap && after != before)
    }

    @Test("Cada momento tem a sua duração e o seu modo no shader")
    func durationsAndModes() {
        let kinds: [CardMoments.Moment.Kind] = [.arrival, .receive, .snap]
        let moments = kinds.enumerated().map { CardMoments.Moment(kind: $1, serial: $0) }
        #expect(moments.map(\.duration) == [0.45, 0.3, 0.25])
        #expect(moments.map(\.mode) == [0, 1, 2])
    }
}
