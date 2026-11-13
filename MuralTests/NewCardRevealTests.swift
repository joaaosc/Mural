import CoreGraphics
import Testing

@testable import Mural

@Suite("Rolar até o cartão novo")
@MainActor
struct NewCardRevealTests {
    private let visible = CGRect(x: 500, y: 400, width: 1000, height: 600)

    @Test("Cartão inteiro na área visível não rola")
    func insideDoesNotScroll() {
        #expect(NewCardReveal.center(of: CGRect(x: 800, y: 600, width: 120, height: 150), visible: visible) == nil)
    }

    @Test("Cartão fora, ou só em parte, leva o mural até o centro dele")
    func outsideScrollsToCenter() {
        #expect(NewCardReveal.center(of: CGRect(x: 80, y: 80, width: 120, height: 150), visible: visible) == CGPoint(x: 140, y: 155))
        #expect(NewCardReveal.center(of: CGRect(x: 1450, y: 600, width: 120, height: 150), visible: visible) == CGPoint(x: 1510, y: 675))
    }

    @Test("Sem área visível medida não há rolagem")
    func emptyVisibleDoesNothing() {
        #expect(NewCardReveal.center(of: CGRect(x: 0, y: 0, width: 120, height: 150), visible: .zero) == nil)
    }
}
