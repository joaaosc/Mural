import Foundation
import Testing

@testable import Mural

@Suite("Momentos dos cartões")
@MainActor
struct CardMomentsTests {
    @Test("Até 8 cartões tocam de uma vez; passou disso, nenhum toca. Um momento novo no mesmo cartão toca de novo")
    func capAndReplay() throws {
        let moments = CardMoments()
        let few = (0..<CardMoments.maximumAtOnce).map { _ in UUID() }
        moments.start(.arrival, for: few, now: 100)
        #expect(few.compactMap { moments.moment(for: $0) }.count == CardMoments.maximumAtOnce)

        // Colar 50 cartões: nenhum ganha o momento (nem os primeiros).
        let many = (0..<50).map { _ in UUID() }
        moments.start(.arrival, for: many, now: 101)
        #expect(many.allSatisfy { moments.moment(for: $0) == nil })
        // Um a mais que o teto já passa dele.
        let justOver = (0...CardMoments.maximumAtOnce).map { _ in UUID() }
        moments.start(.arrival, for: justOver, now: 101)
        #expect(justOver.allSatisfy { moments.moment(for: $0) == nil })

        let before = try #require(moments.moment(for: few[0]))
        moments.start(.snap, for: [few[0]], now: 102)
        let after = try #require(moments.moment(for: few[0]))
        #expect(after.kind == .snap && after != before)
    }

    @Test("Só vale tocar enquanto o momento não acabou, com uma folga para o onChange atrasado: o cartão que volta depois não o repete")
    func freshness() {
        // A chegada dura 0,25 s e a folga é de 0,3 s: fresca até 0,55 s depois do começo.
        let arrival = CardMoments.Moment(kind: .arrival, serial: 1, startedAt: 10)
        #expect(arrival.isFresh(at: 10))
        #expect(arrival.isFresh(at: 10.4))
        #expect(arrival.isFresh(at: 10.5))
        #expect(arrival.isFresh(at: 10.54))
        #expect(!arrival.isFresh(at: 10.56))
        #expect(!arrival.isFresh(at: 60))
        // O encaixe dura 0,25 s: fresco até 0,55 s.
        let snap = CardMoments.Moment(kind: .snap, serial: 2, startedAt: 10)
        #expect(snap.isFresh(at: 10.3))
        #expect(snap.isFresh(at: 10.54))
        #expect(!snap.isFresh(at: 10.56))
    }

    @Test("Toca o momento fresco que o cartão ainda não tocou; o velho e o repetido não, e uma série nova toca de novo")
    func playDecision() {
        let first = CardMoments.Moment(kind: .arrival, serial: 1, startedAt: 10)
        // O cartão recém-criado, que nasce com o momento (nada tocado ainda).
        #expect(first.shouldPlay(afterSerial: nil, at: 10.1))
        // O que volta de outra aba muito depois.
        #expect(!first.shouldPlay(afterSerial: nil, at: 60))
        // O mesmo momento chegando de novo (o ambiente que liga e desliga): já tocou.
        #expect(!first.shouldPlay(afterSerial: 1, at: 10.1))
        // Um momento novo no mesmo cartão, mesmo do mesmo tipo: série nova.
        let second = CardMoments.Moment(kind: .arrival, serial: 2, startedAt: 10.2)
        #expect(second.shouldPlay(afterSerial: 1, at: 10.3))
        // Mas um novo que já passou da folga não toca.
        #expect(!second.shouldPlay(afterSerial: 1, at: 11))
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

    @Test("Cada momento tem a sua duração")
    func durations() {
        let kinds: [CardMoments.Moment.Kind] = [.arrival, .receive, .snap, .dissolve]
        let moments = kinds.enumerated().map { CardMoments.Moment(kind: $1, serial: $0, startedAt: 0) }
        #expect(moments.map(\.duration) == [0.25, 0.3, 0.25, 0.32])
    }

    @Test("Receber e encaixar são pulsos de escala (3 % e 1,5 %) que voltam a 1; sem momento, o cartão fica como está")
    func pulses() {
        for (kind, peak) in [(CardMoments.Moment.Kind.receive, 1.03), (.snap, 1.015)] {
            #expect(CardMoments.look(of: kind, progress: 0) == (1, 1))
            #expect(abs(CardMoments.look(of: kind, progress: 0.5).scale - peak) < 1e-9)
            #expect(CardMoments.look(of: kind, progress: 0.5).opacity == 1)
            let end = CardMoments.look(of: kind, progress: 1)
            #expect(abs(end.scale - 1) < 1e-9 && end.opacity == 1)
        }
        #expect(CardMoments.look(of: nil, progress: 0.5) == (1, 1))
    }

    @Test("Apagar: opacidade 1 → 0 e escala 1 → 0,96, e o cartão termina invisível")
    func dissolveLook() {
        #expect(CardMoments.look(of: .dissolve, progress: 0) == (1, 1))
        let end = CardMoments.look(of: .dissolve, progress: 1)
        #expect(abs(end.scale - 0.96) < 1e-9 && end.opacity == 0)
        var previous = 1.0
        for step in 1...10 {
            let opacity = CardMoments.look(of: .dissolve, progress: Double(step) / 10).opacity
            #expect(opacity <= previous)
            previous = opacity
        }
    }

    @Test("A chegada é entrada simples: cresce de 96 % a 100 % e ganha opacidade, sem passar de 1")
    func arrivalIsASimpleEntrance() {
        let start = CardMoments.arrivalLook(progress: 0)
        #expect(start.scale == 0.96 && start.opacity == 0)
        #expect(CardMoments.look(of: .arrival, progress: 0) == (0.96, 0))
        let end = CardMoments.arrivalLook(progress: 1)
        #expect(end.scale == 1 && end.opacity == 1)
        var previous = start
        for step in 1...10 {
            let look = CardMoments.arrivalLook(progress: Double(step) / 10)
            #expect(look.scale >= previous.scale && look.opacity >= previous.opacity && look.scale <= 1 && look.opacity <= 1)
            previous = look
        }
        #expect(CardMoments.arrivalLook(progress: -1).opacity == 0 && CardMoments.arrivalLook(progress: 3).opacity == 1)
    }
}
