import SwiftUI
import Testing

@testable import Mural

/// A passada de luz das telas que assentam: o que dá para conferir sem a tela é o teto de duração dos efeitos transitórios.
@Suite("Passada de luz das telas")
struct ScreenSheenTests {
    @Test("A passada dura no máximo 0,5 s, na forma retangular das folhas e na arredondada do Abrir Rápido")
    func durationIsWithinTheCeiling() {
        #expect(ScreenSheen<Rectangle>.duration <= 0.5)
        #expect(ScreenSheen<RoundedRectangle>.duration <= 0.5)
        #expect(ScreenSheen<Rectangle>.duration > 0)
    }
}
