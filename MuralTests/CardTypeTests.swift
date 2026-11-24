import SwiftUI
import Testing

@testable import Mural

@Suite("Escala de letra dos cartões")
@MainActor
struct CardTypeTests {
    @Test("Nenhuma ficha de letra do cartão passa abaixo de 10 pt no tamanho Normal")
    func floorIsRespected() {
        for size in [CardType.titleSize, CardType.bodySize, CardType.captionSize] {
            #expect(size >= CardType.floor, "ficha de \(size) pt")
        }
        #expect(CardType.floor >= 10)
        #expect(CardType.titleSize == 11 && CardType.bodySize == 10 && CardType.captionSize == 10)
    }
}
