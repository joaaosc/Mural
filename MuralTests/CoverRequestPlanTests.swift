import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Plano de pedido de capas")
@MainActor
struct CoverRequestPlanTests {
    private func entries(_ count: Int) -> [BoardLibraryEntry] {
        (0..<count).map { index in
            let id = BoardID()
            return BoardLibraryEntry(manifest: BoardManifest(id: id, name: "Mural \(index)"), route: .saved(id))
        }
    }

    @Test("Poucos murais: todas as capas são pedidas, na ordem")
    func smallLibraryRequestsEverything() {
        let shown = entries(CoverRequestPlan.eagerLimit)
        let planned = CoverRequestPlan.entries(shown: shown, visible: [])
        #expect(planned.map(\.manifest.id) == shown.map(\.manifest.id))
    }

    @Test("Muitos murais: só os da tela, na ordem da lista; nada na tela, nada pedido")
    func largeLibraryRequestsOnlyVisible() {
        let shown = entries(200)
        let visible = Set([shown[150], shown[3], shown[4]].map(\.manifest.id))
        let planned = CoverRequestPlan.entries(shown: shown, visible: visible)
        #expect(planned.map(\.manifest.name) == ["Mural 3", "Mural 4", "Mural 150"])
        #expect(CoverRequestPlan.entries(shown: shown, visible: []).isEmpty)
    }
}
