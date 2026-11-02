import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Células visíveis da galeria")
@MainActor
struct GalleryVisibleCellsTests {
    @Test("O sumiço atrasado da célula antiga não esconde o mural que acabou de reaparecer")
    func lateDisappearKeepsTheBoardVisible() {
        let cells = GalleryVisibleCells()
        let id = BoardID()
        cells.appeared(id)
        // Trocar grade por lista: a célula nova aparece antes de a antiga sumir.
        cells.appeared(id)
        cells.disappeared(id)
        #expect(cells.visible == [id])
        cells.disappeared(id)
        #expect(cells.visible.isEmpty)
        // Um sumiço sem aparecimento correspondente não deixa contagem negativa.
        cells.disappeared(id)
        cells.appeared(id)
        #expect(cells.visible == [id])
    }

    @Test("Pedidos seguidos viram um só: vale o último")
    func scheduleCoalescesRequests() async {
        let cells = GalleryVisibleCells()
        var runs: [Int] = []
        for number in 1...5 {
            cells.schedule(after: .milliseconds(40)) { runs.append(number) }
        }
        try? await Task.sleep(for: .milliseconds(200))
        #expect(runs == [5])
        // `schedule` guarda a galeria só de forma fraca; sem isto o objeto morreria logo depois do último uso.
        withExtendedLifetime(cells) {}
    }
}
