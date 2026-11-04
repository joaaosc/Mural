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

    @Test("5 000 traços curtos viram linhas e caminhos em poucos milissegundos")
    @MainActor
    func fiveThousandStrokesAreCheap() throws {
        let colors = [
            InkColor(red: 0, green: 0, blue: 0), InkColor(red: 220, green: 40, blue: 40), InkColor(red: 30, green: 90, blue: 220),
        ]
        let strokes = (0..<5_000).map { index -> InkStroke in
            let x = Double(index % 100) * 80
            let y = Double(index / 100) * 80
            let points = (0..<30).map { BoardPoint(x: x + Double($0) * 1.5, y: y + sin(Double($0) / 4) * 8) }
            return InkStroke(points: points, width: 2, color: colors[index % colors.count], tool: .pen)
        }
        let clock = ContinuousClock()

        var lines: [MinimapInkLine] = []
        let simplifying = clock.measure { lines = strokes.compactMap(MinimapInkLine.init) }
        #expect(lines.count == strokes.count)

        var content = MinimapContent(items: [])
        let grouping = clock.measure { content = MinimapContent(items: [], ink: lines) }
        #expect(content.inkGroups.count == colors.count)

        let paths = clock.measure {
            for group in content.inkGroups { _ = MinimapArtworkCache.path(ofLines: group.lines) }
        }
        print("Minimapa: \(strokes.count) traços; simplificar \(simplifying), agrupar \(grouping), caminhos \(paths)")

        #expect(simplifying < .milliseconds(1_000))
        #expect(grouping < .milliseconds(250))
        #expect(paths < .milliseconds(250))
    }
}
