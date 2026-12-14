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

@Suite("Área visível durante a escala da pinça")
struct LiveVisibleRectTests {
    @Test("Sem escala nem deslocamento a área é a mesma, e uma escala inválida não muda nada")
    func identityAndInvalidScale() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 200)
        let anchor = CGPoint(x: 77, y: 33)
        #expect(CanvasZoom.liveVisibleRect(rect, anchor: anchor, scale: 1, translation: .zero) == rect)
        #expect(CanvasZoom.liveVisibleRect(rect, anchor: anchor, scale: 0, translation: .zero) == rect)
        #expect(CanvasZoom.liveVisibleRect(rect, anchor: anchor, scale: .nan, translation: .zero) == rect)
    }

    @Test("Ampliar 2× mostra metade da área em volta da âncora; o deslocamento leva a área para o lado contrário")
    func scaleAndTranslation() {
        let rect = CGRect(x: 0, y: 0, width: 800, height: 600)
        let anchor = CGPoint(x: 400, y: 300)
        #expect(
            CanvasZoom.liveVisibleRect(rect, anchor: anchor, scale: 2, translation: .zero)
                == CGRect(x: 200, y: 150, width: 400, height: 300))
        #expect(
            CanvasZoom.liveVisibleRect(rect, anchor: anchor, scale: 2, translation: CGSize(width: 100, height: -50))
                == CGRect(x: 150, y: 175, width: 400, height: 300))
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

    @Test("Reconfigurar o mural com outro zoom não mexe no retângulo do minimapa até chegar a próxima área visível")
    @MainActor
    func configuringWithANewZoomWaitsForTheNextVisibleRect() {
        let origin = CanvasZoom.origin
        let controller = makeController()
        scroll(controller, to: CGPoint(x: origin.x + 100, y: origin.y + 50))
        #expect(controller.minimapViewport.rect == CGRect(x: 100, y: 50, width: 800, height: 600))

        // A área visível ainda é a de antes: com o zoom novo ela sairia como (200, 100, 1 600, 1 200), um retângulo que nunca existiu.
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: 0.5, anchor: .origin))
        #expect(controller.minimapViewport.rect == CGRect(x: 100, y: 50, width: 800, height: 600))

        // A geometria nova do ScrollView chega, e aí o retângulo segue o zoom novo.
        scroll(controller, to: CGPoint(x: origin.x + 120, y: origin.y + 60))
        #expect(controller.minimapViewport.rect == CGRect(x: 240, y: 120, width: 1_600, height: 1_200))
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

    // MARK: Pinça

    /// Guarda o fim do assentamento em vez de rodá-lo: o teste decide quando o zoom real é aplicado.
    @MainActor
    private final class SettleCapture {
        var completion: (() -> Void)?
    }

    @MainActor
    private func makeSettlingController() -> (CanvasZoomController, SettleCapture) {
        let capture = SettleCapture()
        let controller = CanvasZoomController { changes, completion in
            changes()
            capture.completion = completion
        }
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: 1, anchor: .origin))
        controller.minimapViewport.activate()
        return (controller, capture)
    }

    private func isClose(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 0.001) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
    }

    @Test("Na pinça o retângulo acompanha a escala visual, em volta do ponto entre os dedos")
    @MainActor
    func pinchMovesTheRectLive() {
        let controller = makeController()
        scroll(controller, to: CanvasZoom.origin)
        #expect(controller.minimapViewport.rect == CGRect(x: 0, y: 0, width: 800, height: 600))

        controller.pinchChanged(magnification: 2, startLocation: CGPoint(x: 400, y: 300))
        #expect(controller.minimapViewport.rect == CGRect(x: 200, y: 150, width: 400, height: 300))
    }

    @Test("Cancelar a pinça ou receber uma escala inválida restaura o zoom e o minimapa")
    @MainActor
    func cancelledPinchRestoresViewport() {
        let controller = makeController()
        scroll(controller, to: CanvasZoom.origin)
        let original = controller.minimapViewport.rect
        for cancelled in [true, false] {
            controller.pinchChanged(magnification: 2, startLocation: CGPoint(x: 400, y: 300))
            #expect(controller.minimapViewport.rect != original)
            if cancelled {
                controller.cancelPinchIfActive()
            } else {
                controller.pinchEnded(magnification: .nan)
            }
            #expect(controller.liveScale == 1)
            #expect(controller.minimapViewport.rect == original)
        }
    }

    /// O retângulo depois do quadro final do assentamento e depois do zoom real aplicado.
    @MainActor
    private func settledRects(magnification: CGFloat, content: CGRect? = nil) -> (live: CGRect, committed: CGRect) {
        let (controller, capture) = makeSettlingController()
        if let content { controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [content]) }
        scroll(controller, to: CanvasZoom.origin)
        controller.pinchChanged(magnification: magnification, startLocation: CGPoint(x: 400, y: 300))
        controller.pinchEnded(magnification: magnification)
        let live = controller.minimapViewport.rect
        capture.completion?()
        return (live, controller.minimapViewport.rect)
    }

    @Test("Ao soltar, o retângulo assenta junto com o mural e o zoom real não o faz saltar")
    @MainActor
    func settlingMatchesTheCommit() {
        // Aproximar, sem centralizar.
        let zoomIn = settledRects(magnification: 1.5)
        #expect(isClose(zoomIn.live, CGRect(x: 200 / 1.5, y: 100, width: 800 / 1.5, height: 400)))
        #expect(isClose(zoomIn.live, zoomIn.committed))
        // Afastar com os cartões centralizados: o assentamento leva também um deslocamento.
        let zoomOut = settledRects(magnification: 0.6, content: CGRect(x: 0, y: 0, width: 4_000, height: 3_000))
        #expect(isClose(zoomOut.live, CGRect(x: 800 / 0.6, y: 1_000, width: 800 / 0.6, height: 1_000)))
        #expect(isClose(zoomOut.live, zoomOut.committed))
        // Passar do máximo: o elástico volta a 250 %.
        let overshoot = settledRects(magnification: 3)
        #expect(isClose(overshoot.live, CGRect(x: 240, y: 180, width: 320, height: 240)))
        #expect(isClose(overshoot.live, overshoot.committed))
    }

    @Test("Uma medida nova do ScrollView no meio da pinça não desfaz o retângulo vivo")
    @MainActor
    func scrollMetricsDuringPinchKeepTheLiveRect() {
        let controller = makeController()
        scroll(controller, to: CanvasZoom.origin)
        controller.pinchChanged(magnification: 2, startLocation: CGPoint(x: 400, y: 300))
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: CanvasZoom.origin, containerSize: viewport,
                contentSize: CGSize(width: contentSize.width + 1, height: contentSize.height)))
        #expect(controller.minimapViewport.rect == CGRect(x: 200, y: 150, width: 400, height: 300))
    }

    @Test("Sair no meio da pinça devolve o retângulo à área sem escala; no meio do assentamento, à confirmada")
    @MainActor
    func leavingResetsTheLiveRect() {
        let pinching = makeController()
        scroll(pinching, to: CanvasZoom.origin)
        pinching.pinchChanged(magnification: 2, startLocation: CGPoint(x: 400, y: 300))
        pinching.prepareToLeave()
        #expect(pinching.minimapViewport.rect == CGRect(x: 0, y: 0, width: 800, height: 600))

        let (settling, _) = makeSettlingController()
        scroll(settling, to: CanvasZoom.origin)
        settling.pinchChanged(magnification: 1.5, startLocation: CGPoint(x: 400, y: 300))
        settling.pinchEnded(magnification: 1.5)
        settling.prepareToLeave()
        #expect(settling.liveScale == 1)
        #expect(isClose(settling.minimapViewport.rect, CGRect(x: 200 / 1.5, y: 100, width: 800 / 1.5, height: 400)))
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
