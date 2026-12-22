import SwiftUI
import Testing

@testable import Mural

@Suite("Escala de letra dos cartões")
@MainActor
struct CardTypeTests {
    @Test("A letra do post-it varia menos que o papel e respeita os extremos")
    func stickyType() {
        #expect(StickyCard.fontSize(scale: 0.5) == 11)
        #expect(StickyCard.fontSize(scale: 1) == 13)
        #expect(StickyCard.fontSize(scale: 2) == 16)
    }

    @Test("A lista reserva o título e só inclui entradas inteiras")
    func checklistCapacity() {
        #expect(ChecklistCard.entryLimit(height: 55) == 0)
        #expect(ChecklistCard.entryLimit(height: 56) == 1)
        #expect([220, 280, 340].map { ChecklistCard.entryLimit(height: $0) } == [9, 12, 15])
    }

    @Test("Nenhuma ficha de letra do cartão passa abaixo de 10 pt no tamanho Normal")
    func floorIsRespected() {
        for size in [CardType.titleSize, CardType.bodySize, CardType.captionSize] {
            #expect(size >= CardType.floor, "ficha de \(size) pt")
        }
        #expect(CardType.floor >= 10)
        #expect(CardType.noteTitleSize == 17 && CardType.noteTitleSize > CardType.titleSize)
        #expect(CardType.titleSize == 14 && CardType.bodySize == 13 && CardType.captionSize == 11)
    }
}
