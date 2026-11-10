import CoreGraphics
import Foundation
import Testing

@testable import Mural

/// A onda de luz do clique numa barra flutuante: o estado dela (onde nasce, quando acaba, o que a substitui).
@Suite("Onda do clique nas barras")
struct ControlRippleTests {
    @Test("A primeira onda guarda o ponto e o instante, e vale por 0,45 s")
    func firstRippleKeepsPointAndExpires() {
        let ripple = ClickRipple.first(at: CGPoint(x: 40, y: 12), now: 10)
        #expect(ripple.origin == CGPoint(x: 40, y: 12))
        #expect(ripple.startedAt == 10)
        #expect(ripple.isActive(at: 10))
        #expect(ripple.isActive(at: 10.44))
        #expect(!ripple.isActive(at: 10.46))
        #expect(!ripple.isActive(at: 60))
    }

    @Test("Um clique novo substitui a onda: série nova, ponto novo, tempo novo (uma onda por barra)")
    func newClickReplacesTheRipple() {
        let first = ClickRipple.first(at: CGPoint(x: 10, y: 10), now: 1)
        let second = first.replaced(byClickAt: CGPoint(x: 90, y: 14), now: 1.2)
        #expect(second.serial == first.serial + 1)
        #expect(second.origin == CGPoint(x: 90, y: 14))
        #expect(second.startedAt == 1.2)
        // No mesmo ponto também é uma onda nova: a série é o que faz o animador tocar de novo.
        let third = second.replaced(byClickAt: second.origin, now: 1.3)
        #expect(third.serial != second.serial)
        #expect(third != second)
    }

    @Test("A onda dura menos que o teto de 0,5 s dos efeitos transitórios")
    func durationIsWithinTheCeiling() {
        #expect(ClickRipple.duration <= 0.5)
    }
}
