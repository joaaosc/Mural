import AppKit
import MuralKit
import SwiftUI
import Synchronization
import Testing

@testable import Mural

// `BoardModel.preview()` e o contador da chave do miniplayer só existem em DEBUG.
#if DEBUG

/// Trabalho que o mural fazia sem nada mudar para quem vê: a chave do miniplayer juntada view por view e a área útil publicada a
/// cada quadro da animação da barra lateral.
@Suite("Trabalho do mural por quadro", .serialized)
@MainActor
struct CanvasFrameWorkTests {
    @Test("A chave do miniplayer não é juntada pela árvore do mural")
    func obstacleKeyIsNotReducedThroughCards() async throws {
        let zoom = CanvasZoomController()
        NowPlayingObstacleKey.reduceCount.store(0, ordering: .relaxed)
        let (window, host) = Self.window(model: BoardModel.preview(), zoom: zoom)
        defer { Self.close(window) }
        try await Self.settle(host)
        // A janela muda de tamanho: o recorte e as camadas dos cartões são refeitos.
        window.setContentSize(CGSize(width: 700, height: 600))
        try await Self.settle(host)
        #expect(zoom.viewport.width > 0, "o mural deveria ter sido medido")
        let reduced = NowPlayingObstacleKey.reduceCount.load(ordering: .relaxed)
        #expect(reduced == 0, "a chave passou pelo mural \(reduced) vezes")
    }

    @Test("Durante a animação da barra lateral a área útil observada fica parada e assenta no fim")
    func viewportHoldsDuringSidebarTransition() async throws {
        let model = BoardModel.preview()
        let zoom = CanvasZoomController()
        let (window, host) = Self.window(model: model, zoom: zoom)
        defer { Self.close(window) }
        try await Self.settle(host)
        let start = zoom.viewport
        #expect(start.width > 0, "o mural deveria ter sido medido")

        host.rootView = Host(model: model, zoom: zoom, isSidebarTransitioning: true)
        try await Self.settle(host)
        window.setContentSize(CGSize(width: 760, height: 700))
        try await Self.settle(host)
        #expect(zoom.viewport == start, "a área útil mudou no meio da animação")
        #expect(zoom.visibleRect.width < start.width, "a geometria de rolagem deveria seguir em dia")

        host.rootView = Host(model: model, zoom: zoom, isSidebarTransitioning: false)
        try await Self.settle(host)
        #expect(zoom.viewport.width < start.width, "a área útil deveria assentar no fim da animação")
    }

    @Test("Se o mural sai da árvore no meio da animação da barra lateral, a trava da área útil é solta")
    func viewportHoldReleasesWhenTheBoardDisappears() async throws {
        let model = BoardModel.preview()
        let zoom = CanvasZoomController()
        let (window, host) = Self.window(model: model, zoom: zoom)
        defer { Self.close(window) }
        try await Self.settle(host)

        host.rootView = Host(model: model, zoom: zoom, isSidebarTransitioning: true)
        try await Self.settle(host)
        #expect(zoom.holdsViewport, "a trava deveria estar ligada durante a animação")

        window.contentView = nil
        try await Self.settle(host)
        #expect(!zoom.holdsViewport, "a trava ficou presa com o mural fora da árvore")
    }

    private static func window(model: BoardModel, zoom: CanvasZoomController) -> (NSWindow, NSHostingView<Host>) {
        let host = NSHostingView(rootView: Host(model: model, zoom: zoom, isSidebarTransitioning: false))
        host.sizingOptions = []
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1_000, height: 700), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        return (window, host)
    }

    private static func close(_ window: NSWindow) {
        window.orderOut(nil)
        window.contentView = nil
    }

    /// Deixa a janela desenhar alguns quadros, com folga para a máquina ocupada.
    private static func settle(_ host: NSView) async throws {
        for _ in 0..<10 {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(30))
        }
    }
}

/// O mural de exemplo, com o sinal da animação da barra lateral vindo de fora como na janela (`SidebarTransition`).
private struct Host: View {
    let model: BoardModel
    let zoom: CanvasZoomController
    let isSidebarTransitioning: Bool
    @Namespace private var namespace
    @State private var focus = FolderFocus()
    @State private var boardID = BoardID()

    var body: some View {
        BoardCanvasView(
            model: model, hero: HeroContext(namespace: namespace, isEnabled: true, presented: []), filter: nil, zoom: zoom,
            onOpen: { _ in }, boardID: boardID, generation: 0
        )
        .environment(focus)
        .environment(\.isSidebarTransitioning, isSidebarTransitioning)
        // Lê a chave como a janela (`MuralWindowView.detail`). Só esta suíte a lê: o contador global não recebe chamadas de outras.
        .overlayPreferenceValue(NowPlayingObstacleKey.self) { anchors in
            GeometryReader { proxy in
                let frames = anchors.map { proxy[$0] }
                Color.clear.accessibilityHidden(frames.isEmpty)
            }
        }
    }
}

#endif
