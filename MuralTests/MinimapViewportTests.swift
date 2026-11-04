import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Área visível do minimapa")
struct MinimapViewportTests {
    @Test("Sem o minimapa na tela nada é publicado; ao aparecer, já nasce com a área de agora")
    @MainActor
    func publishesOnlyWhileActive() {
        let viewport = MinimapViewport()
        viewport.receive(CGRect(x: 10, y: 10, width: 800, height: 600))
        #expect(viewport.rect == .zero)

        viewport.activate()
        #expect(viewport.rect == CGRect(x: 10, y: 10, width: 800, height: 600))

        viewport.deactivate()
        viewport.receive(CGRect(x: 500, y: 500, width: 800, height: 600))
        #expect(viewport.rect == CGRect(x: 10, y: 10, width: 800, height: 600))
    }

    @Test("Variação de menos de 1 pt do mural não é publicada")
    @MainActor
    func ignoresTinyChanges() {
        let viewport = MinimapViewport()
        viewport.activate()
        viewport.receive(CGRect(x: 100, y: 100, width: 800, height: 600))
        viewport.receive(CGRect(x: 100.4, y: 99.7, width: 800.2, height: 600))
        #expect(viewport.rect == CGRect(x: 100, y: 100, width: 800, height: 600))

        viewport.receive(CGRect(x: 101, y: 100, width: 800, height: 600))
        #expect(viewport.rect == CGRect(x: 101, y: 100, width: 800, height: 600))
    }

    @Test("Uma área vazia (janela ainda sem medida) não é publicada")
    @MainActor
    func ignoresEmptyRects() {
        let viewport = MinimapViewport()
        viewport.activate()
        viewport.receive(CGRect(x: 100, y: 100, width: 800, height: 600))
        viewport.receive(.zero)
        #expect(viewport.rect == CGRect(x: 100, y: 100, width: 800, height: 600))
    }
}

@Suite("Controlador de zoom e minimapa")
struct MinimapControllerTests {
    private let viewport = CGSize(width: 800, height: 600)
    private let contentSize = CGSize(width: 20_000, height: 15_000)

    @MainActor
    private func makeController(zoom: Double = 1) -> CanvasZoomController {
        let controller = CanvasZoomController()
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: zoom, anchor: .origin))
        controller.minimapViewport.activate()
        return controller
    }

    @MainActor
    private func scroll(_ controller: CanvasZoomController, to offset: CGPoint) {
        controller.apply(CanvasScrollMetrics(contentOffset: offset, containerSize: viewport, contentSize: contentSize))
    }

    @Test("A rolagem real publica a área visível em pontos do mural, sem a folga nem o zoom")
    @MainActor
    func scrollPublishesTheLogicalRect() {
        let origin = CanvasZoom.origin
        let controller = makeController()
        scroll(controller, to: CGPoint(x: origin.x + 100, y: origin.y + 50))
        #expect(controller.minimapViewport.rect == CGRect(x: 100, y: 50, width: 800, height: 600))

        let zoomed = makeController(zoom: 0.5)
        scroll(zoomed, to: CGPoint(x: origin.x + 100, y: origin.y + 50))
        #expect(zoomed.minimapViewport.rect == CGRect(x: 200, y: 100, width: 1_600, height: 1_200))
    }

    @Test("Clicar no minimapa pede a rolagem que centraliza o ponto e move o retângulo na hora")
    @MainActor
    func scrollToCenterRequestsTheOffset() throws {
        let origin = CanvasZoom.origin
        let controller = makeController()
        scroll(controller, to: origin)

        controller.scroll(toCenter: CGPoint(x: 500, y: 300))
        let request = try #require(controller.scrollRequest)
        #expect(request.point == CGPoint(x: origin.x + 500 - 400, y: origin.y + 300 - 300))
        #expect(controller.visibleRect.origin == request.point)
        #expect(controller.minimapViewport.rect == CGRect(x: 100, y: 0, width: 800, height: 600))
    }

    @Test("O mesmo ponto pedido de novo, ou um passo de menos de meio ponto, não repete a rolagem")
    @MainActor
    func repeatedCentersAreCoalesced() throws {
        let origin = CanvasZoom.origin
        let controller = makeController()
        scroll(controller, to: origin)

        controller.scroll(toCenter: CGPoint(x: 500, y: 300))
        let first = try #require(controller.scrollRequest)
        controller.scroll(toCenter: CGPoint(x: 500, y: 300))
        controller.scroll(toCenter: CGPoint(x: 500.3, y: 300.2))
        #expect(controller.scrollRequest == first)

        controller.scroll(toCenter: CGPoint(x: 510, y: 300))
        #expect(controller.scrollRequest?.id == first.id + 1)
    }

    @Test("A rolagem pedida pelo minimapa não passa do começo do mural")
    @MainActor
    func scrollToCenterIsClamped() throws {
        let controller = makeController()
        scroll(controller, to: CGPoint(x: 5_000, y: 5_000))

        controller.scroll(toCenter: CGPoint(x: -90_000, y: -90_000))
        let request = try #require(controller.scrollRequest)
        #expect(request.point == .zero)
    }

    @Test("Sem janela medida o pedido é ignorado")
    @MainActor
    func scrollToCenterNeedsAViewport() {
        let controller = makeController()
        let before = controller.scrollRequest
        controller.scroll(toCenter: CGPoint(x: 500, y: 300))
        #expect(controller.scrollRequest == before)
    }

    @Test("O fim da navegação grava a posição nova no estado do mural")
    @MainActor
    func finishingNavigationPersistsTheCenter() throws {
        let origin = CanvasZoom.origin
        let controller = makeController()
        scroll(controller, to: origin)
        var recorded: [CanvasWorkspaceState] = []
        controller.onWorkspaceChange = { recorded.append($0) }

        controller.scroll(toCenter: CGPoint(x: 1_000, y: 800))
        #expect(recorded.isEmpty)
        controller.finishMinimapNavigation()

        let state = try #require(recorded.first)
        #expect(recorded.count == 1)
        let center = try #require(state.logicalCenter)
        #expect(abs(center.x - 1_000) < 0.001)
        #expect(abs(center.y - 800) < 0.001)
    }
}
