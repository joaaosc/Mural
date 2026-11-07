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
        moments.start(.arrival, for: ids, now: 100)
        #expect(ids.compactMap { moments.moment(for: $0) }.count == CardMoments.maximumAtOnce)

        let before = try #require(moments.moment(for: ids[0]))
        moments.start(.snap, for: [ids[0]], now: 101)
        let after = try #require(moments.moment(for: ids[0]))
        #expect(after.kind == .snap && after != before)
    }

    @Test("Só vale tocar enquanto o momento não acabou: o cartão que volta depois não o repete")
    func freshness() {
        let arrival = CardMoments.Moment(kind: .arrival, serial: 1, startedAt: 10)
        #expect(arrival.isFresh(at: 10))
        #expect(arrival.isFresh(at: 10.4))
        #expect(!arrival.isFresh(at: 10.5))
        #expect(!arrival.isFresh(at: 60))
        let snap = CardMoments.Moment(kind: .snap, serial: 2, startedAt: 10)
        #expect(!snap.isFresh(at: 10.3))
    }

    @Test("Cada cartão tem a sua caixa: um momento num cartão não toca a caixa dos outros, e sair do mural a esquece")
    func slotsAreIndependent() {
        let moments = CardMoments()
        let one = UUID()
        let other = UUID()
        let otherSlot = moments.slot(for: other)
        moments.start(.receive, for: [one], now: 5)
        #expect(otherSlot.moment == nil)
        #expect(moments.moment(for: one)?.kind == .receive)

        moments.forget(one)
        #expect(moments.moment(for: one) == nil)
    }

    @Test("Cada momento tem a sua duração e o seu modo no shader")
    func durationsAndModes() {
        let kinds: [CardMoments.Moment.Kind] = [.arrival, .receive, .snap]
        let moments = kinds.enumerated().map { CardMoments.Moment(kind: $1, serial: $0, startedAt: 0) }
        #expect(moments.map(\.duration) == [0.45, 0.3, 0.25])
        #expect(moments.map(\.mode) == [0, 1, 2])
    }
}
