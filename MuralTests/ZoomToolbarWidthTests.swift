import AppKit
import Foundation
import MuralKit
import Testing

@testable import Mural

/// A cápsula do zoom na barra da janela não pode mudar de largura quando o número ganha ou perde um algarismo: a barra inteira
/// se mexeria a cada passo do zoom.
@Suite("Zoom na barra: largura fixa", .serialized)
@MainActor
struct ZoomToolbarWidthTests {
    @Test("A cápsula do zoom mede o mesmo de 40 % a 250 %, com dois ou três algarismos")
    func capsuleKeepsItsWidth() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let bar = WindowToolbar(tabs: env.tabs, undoState: UndoState())
        let id = try await env.seed(items: [])
        let tab = try #require(env.tabs.open(.saved(id), title: "Zoom"))
        await waitUntil("a aba carregar") { tab.session.model != nil }

        // O item hospedado de verdade, como a barra o monta, com o zoom da aba no valor pedido.
        func width(atZoom zoom: Double) throws -> CGFloat {
            tab.session.zoom.configure(workspace: CanvasWorkspaceState(confirmedZoom: zoom))
            let item = try #require(bar.toolbar(bar.toolbar, itemForItemIdentifier: .zoom, willBeInsertedIntoToolbar: false))
            return try #require(item.view).fittingSize.width
        }
        let full = try width(atZoom: 1.0)
        #expect(full > 0, "a hospedagem nunca começa com largura zero")
        for zoom in [0.4, 0.5, 0.77, 1.25, 2.0, 2.5] {
            let measured = try width(atZoom: zoom)
            #expect(measured == full, "\(Int(zoom * 100)) % mede \(measured) pt e 100 % mede \(full) pt")
        }
        await env.finish()
    }

    @Test("A porcentagem do rótulo ganha espaço de algarismo até três algarismos; o texto dos itens e o valor falado ficam sem ele")
    func figureSpacePadsOnlyTheLabel() {
        for percent in [40, 50, 77, 100, 125, 250] {
            let plain = ZoomToolbarMenu.percentText(percent)
            let digits = plain.filter(\.isNumber).count
            #expect(ZoomToolbarMenu.labelPercentText(percent) == String(repeating: "\u{2007}", count: 3 - digits) + plain)
            #expect(!plain.contains("\u{2007}") && !plain.hasPrefix(" "), "\(percent): o texto simples não leva o espaço")
        }
        #expect(ZoomToolbarMenu.labelPercentText(100) == ZoomToolbarMenu.percentText(100), "três algarismos não ganham espaço")
        #expect(ZoomToolbarMenu.labelPercentText(77).hasPrefix("\u{2007}"))
    }
}
