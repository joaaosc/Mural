import AppKit
import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Desenho do minimapa")
struct MinimapDrawingTests {
    #if DEBUG
    @Test("O minimapa que some (rolar, pasta aberta) e volta não monta de novo o desenho do mural")
    @MainActor
    func reappearingKeepsTheArtwork() async throws {
        let suite = try #require(UserDefaults(suiteName: "MinimapArtwork-\(UUID().uuidString)"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MinimapArtwork-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let items = [
            BoardItem(kind: .sticky, title: "a", position: BoardPoint(x: 0, y: 0)),
            BoardItem(kind: .sticky, title: "b", position: BoardPoint(x: 3_000, y: 2_000)),
        ]
        let model = BoardModel(board: Board(items: items), store: BoardStore(directory: directory), persistence: .deferred)
        let zoom = CanvasZoomController()
        zoom.contentGeometry = CanvasZoom.geometry(items: model.rootItems, freeTexts: [])
        zoom.minimapViewport.receive(CGRect(x: 0, y: 0, width: 800, height: 600))
        // A preferência num domínio só do teste: o minimapa ligado, sem depender (nem mexer) no ajuste do app.
        func overlay(_ available: Bool) -> some View {
            MinimapOverlay(model: model, zoom: zoom, isAvailable: available, clearsCreationBar: false).defaultAppStorage(suite)
        }
        let host = NSHostingView(rootView: overlay(true))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }
        let key = ObjectIdentifier(model)
        func draw(for milliseconds: Int, until condition: () -> Bool = { false }) async throws {
            for _ in 0..<(milliseconds / 30) where !condition() {
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(30))
            }
        }

        try await draw(for: 12_000) { MinimapArtworkCache.builds[key] != nil }
        #expect(MinimapArtworkCache.builds[key] == 1, "o minimapa deveria estar na tela")
        host.rootView = overlay(false)
        try await draw(for: 600)
        host.rootView = overlay(true)
        try await draw(for: 600)

        #expect(MinimapArtworkCache.builds[key] == 1, "o desenho foi montado de novo ao reaparecer")
    }
    #endif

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
