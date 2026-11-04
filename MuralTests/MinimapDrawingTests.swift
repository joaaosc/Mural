import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Desenho do minimapa")
struct MinimapDrawingTests {
    @Test("2 000 cartões viram retângulos e caminhos em poucos milissegundos")
    @MainActor
    func twoThousandCardsAreCheap() throws {
        // A fixture guarda a maior parte dos cartões dentro de pastas (só ~400 ficam na raiz). Soltá-los das pastas dá os 2 000 na
        // raiz, o pior caso do minimapa, que só desenha a raiz.
        let items = PerformanceBoardFixture.make(size: .items2000, mediaDensity: .percent50).items.map { item -> BoardItem in
            var loose = item
            loose.parentID = nil
            return loose
        }
        #expect(items.count == 2_000)
        let clock = ContinuousClock()

        var content = MinimapContent(items: [])
        let grouping = clock.measure { content = MinimapContent(items: items) }
        #expect(content.count == items.count)

        var layerCount = 0
        let paths = clock.measure {
            for group in content.groups { _ = MinimapArtworkCache.path(of: group.frames) }
            layerCount = content.groups.count
        }
        print("Minimapa: \(items.count) cartões em \(layerCount) grupos; agrupar \(grouping), montar caminhos \(paths)")

        // Teto largo (a compilação de teste é de depuração): pega um custo quadrático, não variação de máquina.
        #expect(grouping < .milliseconds(250))
        #expect(paths < .milliseconds(250))
    }
}
