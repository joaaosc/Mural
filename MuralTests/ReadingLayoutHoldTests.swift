import CoreGraphics
import MuralKit
import Testing

@testable import Mural

/// A medida da página durante a animação da barra lateral: o texto da nota não reflui a cada quadro.
@Suite("Medida da página congelada")
@MainActor
struct ReadingLayoutHoldTests {
    private func layout(width: CGFloat) -> ReadingLayout {
        ReadingLayout(pageSize: ReadingLayout.steppedPageSize(CGSize(width: width, height: 800)))
    }

    @Test("Sem congelar, a medida mais recente vale")
    func followsTheLatestMeasureWhenNotFrozen() {
        var hold = ReadingLayoutHold()
        #expect(hold.layout == ReadingLayout(available: .zero), "sem medida, valem os mínimos")

        hold.measure(layout(width: 1_000))
        hold.measure(layout(width: 1_240))
        #expect(hold.layout == layout(width: 1_240))
    }

    @Test("Congelada, a medida em uso não muda durante a animação; ao fim, vale a última")
    func holdsTheMeasureUntilTheTransitionEnds() {
        var hold = ReadingLayoutHold()
        hold.measure(layout(width: 1_240))

        hold.setFrozen(true)
        // A animação da barra lateral: uma medida nova a cada 8 pt, 240 pt no total.
        var width: CGFloat = 1_240
        var changes = 0
        var previous = hold.layout
        while width > 1_000 {
            width -= 8
            hold.measure(layout(width: width))
            if hold.layout != previous { changes += 1 }
            previous = hold.layout
        }
        #expect(changes == 0, "o texto da nota não reflui durante a animação")
        #expect(hold.layout == layout(width: 1_240))

        hold.setFrozen(false)
        #expect(hold.layout == layout(width: 1_000), "no fim, a última medida")
    }

    @Test("A primeira medida da página nunca espera: sem medida, congelar não prende nada")
    func freezingBeforeTheFirstMeasureHoldsNothing() {
        var hold = ReadingLayoutHold()
        hold.setFrozen(true)
        hold.measure(layout(width: 1_000))
        #expect(hold.layout == layout(width: 1_000))
    }
}
