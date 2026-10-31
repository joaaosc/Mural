import AppKit
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// Abre o mural de verdade numa janela, com o layout e a rolagem do SwiftUI. Cobre o mural que abria vazio sem depender do
/// Modo de Automação do macOS, que os testes de interface exigem.
@Suite("Abertura do mural", .serialized)
@MainActor
struct CanvasOpeningTests {
    @Test(
        "Os cartões aparecem ao abrir e ao reabrir o mural",
        arguments: [CGSize(width: 1_240, height: 800), CGSize(width: 520, height: 500)])
    func opensWithCardsInView(windowSize: CGSize) async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralCanvasOpening-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = BoardRoute.welcomeDraft(try await library.bootstrap().stableWelcomeID)

        for moment in ["na primeira abertura", "ao reabrir"] {
            let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
            await session.load()
            let model = try #require(session.model)
            let cards = try #require(CanvasZoom.geometry(items: model.rootItems, freeTexts: model.freeTexts))

            let window = show(session, size: windowSize)
            await waitUntil("o mural terminar de abrir \(moment)") { session.restorationPhase == .ready }

            #expect(visibleArea(of: session).contains(cards.center), "os cartões deveriam estar à vista \(moment)")
            window.orderOut(nil)
            window.contentView = nil
            await session.handleWindowWillClose()
        }
    }

    private func show(_ session: BoardWindowSession, size: CGSize) -> NSWindow {
        let host = NSHostingView(rootView: RootView(session: session))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        return window
    }

    /// O que a janela mostra agora, em pontos do mural.
    private func visibleArea(of session: BoardWindowSession) -> CGRect {
        let zoom = session.zoom.zoom
        let origin = session.zoom.canvasOrigin
        let visible = session.zoom.visibleRect
        return CGRect(
            x: (visible.minX - origin.x) / zoom, y: (visible.minY - origin.y) / zoom,
            width: visible.width / zoom, height: visible.height / zoom)
    }
}
