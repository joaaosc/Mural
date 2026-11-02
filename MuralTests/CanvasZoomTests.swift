import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Zoom do mural")
struct CanvasZoomTests {
    @Test("Um assentamento antigo não pode publicar depois de uma nova interação")
    @MainActor
    func staleSettleIsIgnored() {
        var completions: [() -> Void] = []
        let controller = CanvasZoomController { changes, completion in
            changes()
            completions.append(completion)
        }
        controller.scrollOffset = CGPoint(x: 120, y: 80)
        controller.viewport = CGSize(width: 800, height: 600)

        // O primeiro assentamento chega ao limite superior e fica pendente.
        controller.pinchChanged(magnification: 4, startLocation: CGPoint(x: 240, y: 180))
        controller.pinchEnded(magnification: 4)
        // O comando rápido deve partir do alvo pendente, já no limite, e não
        // programar uma multiplicação posterior do zoom antigo.
        controller.zoomIn()

        #expect(completions.count == 2)
        completions[0]()
        #expect(controller.zoom == CanvasZoom.range.upperBound)

        completions[1]()
        #expect(controller.zoom == CanvasZoom.range.upperBound)
        #expect(controller.liveScale == 1)
    }

    @Test("Ajustar à janela invalida um assentamento pendente")
    @MainActor
    func fitInvalidatesPendingSettle() {
        var completions: [() -> Void] = []
        let controller = CanvasZoomController { changes, completion in
            changes()
            completions.append(completion)
        }
        controller.pinchChanged(magnification: 4, startLocation: .zero)
        controller.pinchEnded(magnification: 4)

        controller.contentExtent = CGSize(width: 1920, height: 920)
        controller.viewport = CGSize(width: 1000, height: 800)
        controller.fitToWindow()
        #expect(controller.zoom == 0.5)

        completions[0]()
        #expect(controller.zoom == 0.5)
        #expect(controller.liveScale == 1)
    }

    @Test("Ajustar à janela publica o estado confirmado")
    @MainActor
    func fitPublishesWorkspace() {
        var published: CanvasWorkspaceState?
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        controller.onWorkspaceChange = { published = $0 }
        controller.contentExtent = CGSize(width: 1920, height: 920)
        controller.viewport = CGSize(width: 1000, height: 800)
        controller.scrollOffset = CGPoint(x: 200, y: 100)

        controller.fitToWindow()

        #expect(published?.confirmedZoom == 0.5)
        #expect(published?.logicalCenter == BoardPoint(x: 960, y: 460))
    }

    @Test("Comandos de zoom usam o centro real do retângulo visível")
    @MainActor
    func zoomCommandUsesVisibleRectCenter() {
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        let origin = controller.canvasOrigin
        let offset = CGPoint(x: origin.x + 200, y: origin.y + 100)
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: offset,
                containerSize: CGSize(width: 800, height: 600),
                contentSize: CGSize(width: 12_000, height: 12_000),
                visibleRect: CGRect(origin: offset, size: CGSize(width: 600, height: 400))))

        controller.zoomIn()

        #expect(controller.zoom == 1.25)
        #expect(controller.scrollRequest?.point == CGPoint(x: origin.x + 325, y: origin.y + 175))
    }

    @Test("Centro médio considera todos os elementos e ajuste alcança a borda mais distante")
    func contentGeometry() throws {
        let geometry = try #require(
            CanvasZoom.ContentGeometry(frames: [
                CGRect(x: 0, y: 0, width: 100, height: 100),
                CGRect(x: 100, y: 0, width: 100, height: 100),
                CGRect(x: 900, y: 0, width: 100, height: 100),
            ]))
        #expect(geometry.center == CGPoint(x: 1150.0 / 3.0, y: 50))
        let fit = geometry.fitting(in: CGSize(width: 1000, height: 800), margin: 0)
        #expect(abs(fit - 1000 / (2 * (1000 - 1150.0 / 3.0))) < 0.0001)
    }

    @Test("A folga não muda a posição lógica restaurada")
    @MainActor
    func paddedRestoration() {
        let origin = CGPoint(x: 800, y: 600)
        let center = CGPoint(x: 40, y: 70)
        let viewport = CGSize(width: 800, height: 600)
        let offset = CanvasWorkspaceMath.targetOffset(
            logicalCenter: center, zoom: 0.5, viewport: viewport,
            contentSize: CGSize(width: 2400, height: 1800), origin: origin)
        let restored = CanvasWorkspaceMath.logicalCenter(visibleRect: CGRect(origin: offset, size: viewport), zoom: 0.5, origin: origin)
        #expect(restored == center)
    }

    @Test("Afastar centraliza os elementos")
    @MainActor
    func zoomOutCentersContent() throws {
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        let origin = controller.canvasOrigin
        controller.viewport = CGSize(width: 800, height: 600)
        controller.scrollOffset = origin
        // Largo o bastante para o mínimo de zoom (ajuste à janela) ficar abaixo de 0,8.
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 1100, height: 100)])
        controller.zoomOut()
        #expect(controller.scrollOffset == CGPoint(x: origin.x + 40, y: origin.y - 260))
        #expect(controller.confirmedWorkspace().logicalCenter == BoardPoint(x: 550, y: 50))
    }

    @Test("Reduzir por pinça centraliza o conteúdo")
    @MainActor
    func pinchOutCentersContent() throws {
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        let origin = controller.canvasOrigin
        controller.viewport = CGSize(width: 800, height: 600)
        controller.scrollOffset = origin
        // Largo o bastante para o mínimo de zoom (ajuste à janela) ficar abaixo de 0,8.
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 1100, height: 100)])
        controller.pinchChanged(magnification: 0.8, startLocation: CGPoint(x: 150, y: 100))
        controller.pinchEnded(magnification: 0.8)
        #expect(controller.scrollOffset == CGPoint(x: origin.x + 40, y: origin.y - 260))
        #expect(controller.confirmedWorkspace().logicalCenter == BoardPoint(x: 550, y: 50))
    }

    @Test("Redimensionar a janela não mexe na rolagem")
    @MainActor
    func resizeKeepsScrollPosition() {
        let controller = CanvasZoomController()
        let offset = CGPoint(x: controller.canvasOrigin.x + 100, y: controller.canvasOrigin.y + 100)
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: offset, containerSize: CGSize(width: 800, height: 600), contentSize: CGSize(width: 12_000, height: 12_000)))
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: offset, containerSize: CGSize(width: 1000, height: 700), contentSize: CGSize(width: 12_000, height: 12_000)))
        #expect(controller.scrollRequest == nil)
        #expect(controller.scrollOffset == offset)
    }

    @Test("A área do mural cresce com o conteúdo e dá a mesma folga em qualquer zoom")
    func areaFollowsContent() {
        let small = CanvasZoom.Area(extent: CGSize(width: 300, height: 200), margin: 240, zoom: 1)
        #expect(small.layout == CGSize(width: 2 * CanvasZoom.slack + 540, height: 2 * CanvasZoom.slack + 440))

        let grown = CanvasZoom.Area(extent: CGSize(width: 3_300, height: 200), margin: 240, zoom: 1)
        #expect(grown.layout.width == small.layout.width + 3_000)
        #expect(grown.layout.height == small.layout.height)

        // A folga é igual na tela em qualquer zoom; só o conteúdo escala.
        for zoom in [CanvasZoom.range.lowerBound, 1, CanvasZoom.range.upperBound] {
            let area = CanvasZoom.Area(extent: CGSize(width: 300, height: 200), margin: 240, zoom: zoom)
            #expect(abs(area.slack * zoom - CanvasZoom.slack) < 0.001)
            #expect(abs(area.layout.width - (2 * CanvasZoom.slack + 540 * zoom)) < 0.001)
        }
    }

    @Test("A janela só conta como à vista quando alcança a área dos cartões")
    func contentInView() throws {
        let geometry = try #require(CanvasZoom.ContentGeometry(frames: [CGRect(x: 100, y: 100, width: 200, height: 200)]))
        let viewport = CGSize(width: 800, height: 600)
        #expect(geometry.isInView(center: CGPoint(x: 200, y: 200), viewport: viewport, zoom: 1))
        #expect(!geometry.isInView(center: CGPoint(x: -1_000, y: -1_000), viewport: viewport, zoom: 1))
        // Com o zoom afastado a janela cobre mais do mural e alcança os cartões.
        #expect(geometry.isInView(center: CGPoint(x: -700, y: -500), viewport: viewport, zoom: 0.4))
        // Janela ainda sem medida não decide nada.
        #expect(geometry.isInView(center: CGPoint(x: -1_000, y: -1_000), viewport: .zero, zoom: 1))
    }

    @Test("O centro dos cartões alcança o meio da janela em qualquer zoom, mesmo na maior tela")
    @MainActor
    func centerReachableInLargestWindow() {
        let viewport = CGSize(width: 7_680, height: 4_320)
        let origin = CanvasZoom.origin
        let center = CGPoint(x: 75, y: 95)
        for zoom in [CanvasZoom.range.lowerBound, 1, CanvasZoom.range.upperBound] {
            let area = CanvasZoom.Area(extent: CGSize(width: 150, height: 190), margin: 240, zoom: zoom)
            let offset = CanvasWorkspaceMath.targetOffset(
                logicalCenter: center, zoom: zoom, viewport: viewport, contentSize: area.layout, origin: origin)
            // O limite não cortou o pedido: o centro volta exato, depois do arredondamento da conta.
            let visibleRect = CGRect(origin: offset, size: viewport)
            let restored = CanvasWorkspaceMath.logicalCenter(visibleRect: visibleRect, zoom: zoom, origin: origin)
            #expect(abs(restored.x - center.x) < 0.001)
            #expect(abs(restored.y - center.y) < 0.001)
        }
    }

    @Test("Arrastar durante assentamento invalida callback antigo")
    @MainActor
    func panInterruptsSettle() {
        var completions: [() -> Void] = []
        let controller = CanvasZoomController { changes, completion in
            changes()
            completions.append(completion)
        }
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: CGPoint(x: 500, y: 500),
                containerSize: CGSize(width: 800, height: 600), contentSize: CGSize(width: 3000, height: 2500)))
        controller.zoomIn()
        controller.pan(CGSize(width: 30, height: 20))
        let offset = controller.scrollOffset
        completions[0]()
        #expect(controller.scrollOffset == offset)
        #expect(controller.liveTranslation == .zero)
    }

    @Test("Dentro dos limites, a pinça é direta")
    func insideRangeIsDirect() {
        #expect(CanvasZoom.rubberBanded(1.3) == 1.3)
        #expect(CanvasZoom.rubberBanded(CanvasZoom.range.upperBound) == CanvasZoom.range.upperBound)
    }

    @Test("Fora dos limites, a pinça resiste em vez de travar ou disparar")
    func outsideRangeResists() {
        let upper = CanvasZoom.range.upperBound
        let beyond = CanvasZoom.rubberBanded(upper * 2)
        #expect(beyond > upper, "ainda cede um pouco")
        #expect(beyond < upper * 1.25, "mas bem menos que o gesto")
        #expect(CanvasZoom.rubberBanded(upper * 3) > beyond, "continua crescendo devagar")
        let lower = CanvasZoom.range.lowerBound
        let below = CanvasZoom.rubberBanded(lower / 2)
        #expect(below < lower && below > lower * 0.8)
    }

    @Test("Ao assentar, o zoom fica dentro dos limites")
    func clamping() {
        #expect(CanvasZoom.clamped(10) == CanvasZoom.range.upperBound)
        #expect(CanvasZoom.clamped(0.01) == CanvasZoom.range.lowerBound)
        #expect(CanvasZoom.clamped(1) == 1)
    }

    @Test("O ponto sob a pinça continua no mesmo lugar da tela", arguments: [0.5, 1.6, 2.0])
    func anchorStaysPut(scale: CGFloat) {
        let zoom: CGFloat = 1.2
        let offset = CGPoint(x: 140, y: 60)
        let pointer = CGPoint(x: 300, y: 220)  // posição na janela
        let anchor = CGPoint(x: offset.x + pointer.x, y: offset.y + pointer.y)
        let newOffset = CanvasZoom.offset(keeping: anchor, from: offset, scale: scale)

        // Ponto do mural (sem zoom) que estava sob o ponteiro, antes e depois.
        let before = CGPoint(x: (offset.x + pointer.x) / zoom, y: (offset.y + pointer.y) / zoom)
        let after = CGPoint(x: (newOffset.x + pointer.x) / (zoom * scale), y: (newOffset.y + pointer.y) / (zoom * scale))
        #expect(abs(before.x - after.x) < 0.001 && abs(before.y - after.y) < 0.001)
    }

    @Test("Ajustar à janela faz caber os cartões, sem passar dos limites")
    func fitting() {
        let fit = CanvasZoom.fitting(extent: CGSize(width: 1920, height: 920), in: CGSize(width: 1000, height: 800))
        #expect(fit == 0.5)
        #expect(
            CanvasZoom.fitting(extent: CGSize(width: 10, height: 10), in: CGSize(width: 1000, height: 800)) == CanvasZoom.range.upperBound)
        #expect(CanvasZoom.fitting(extent: .zero, in: .zero) == 1)
    }

    @Test("O mínimo de zoom acompanha o conteúdo: pequeno 100 %, médio o ajuste, enorme o piso")
    func minimumZoomFollowsContent() throws {
        let viewport = CGSize(width: 1000, height: 800)
        let small = try #require(CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 200, height: 200)]))
        #expect(CanvasZoom.minimumZoom(geometry: small, viewport: viewport) == 1)

        let medium = try #require(CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 1920, height: 920)]))
        let expected = medium.fitting(in: viewport)
        #expect(expected > CanvasZoom.range.lowerBound && expected < 1)
        #expect(CanvasZoom.minimumZoom(geometry: medium, viewport: viewport) == expected)

        let huge = try #require(CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 20_000, height: 15_000)]))
        #expect(CanvasZoom.minimumZoom(geometry: huge, viewport: viewport) == CanvasZoom.range.lowerBound)
    }

    @Test("Afastar, a pinça e o menu param no mínimo do conteúdo")
    @MainActor
    func commandsRespectMinimumZoom() {
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        controller.viewport = CGSize(width: 1000, height: 800)
        controller.scrollOffset = controller.canvasOrigin
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 200, height: 200)])
        #expect(controller.minimumZoom == 1)

        controller.zoomOut()
        #expect(controller.zoom == 1)
        controller.setZoom(0.5)
        #expect(controller.zoom == 1)
        controller.pinchChanged(magnification: 0.5, startLocation: .zero)
        controller.pinchEnded(magnification: 0.5)
        #expect(controller.zoom == 1)

        controller.setZoom(1.5)
        #expect(controller.zoom == 1.5)
        controller.setZoom(10)
        #expect(controller.zoom == CanvasZoom.range.upperBound)
    }

    /// Um controlador cujo zoom salvo (0,6) está abaixo do mínimo atual (1), como um mural que acabou de ganhar cartões.
    @MainActor
    private func controllerBelowMinimum(published: @escaping (CanvasWorkspaceState) -> Void = { _ in })
        -> CanvasZoomController
    {
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        controller.viewport = CGSize(width: 1000, height: 800)
        controller.scrollOffset = controller.canvasOrigin
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: 0.6, anchor: .origin))
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 200, height: 200)])
        controller.onWorkspaceChange = published
        return controller
    }

    @Test("Um zoom já abaixo do mínimo não sobe sozinho em afastar, aproximar nem no menu")
    @MainActor
    func zoomBelowMinimumDoesNotRiseByItself() {
        let controller = controllerBelowMinimum()
        #expect(controller.minimumZoom == 1)
        #expect(controller.zoom == 0.6)

        controller.zoomOut()
        #expect(controller.zoom == 0.6)
        controller.setZoom(0.3)
        #expect(controller.zoom == 0.6)
        controller.setZoom(0.6)
        #expect(controller.zoom == 0.6)
        controller.pinchChanged(magnification: 0.5, startLocation: .zero)
        controller.pinchEnded(magnification: 0.5)
        #expect(controller.zoom == 0.6)

        // Aproximar é pedido explícito de zoom maior: parte do zoom atual, sem pular para o mínimo.
        controller.zoomIn()
        #expect(abs(controller.zoom - 0.75) < 0.0001)
    }

    @Test("A pinça abaixo de um mínimo intermediário assenta no mínimo")
    @MainActor
    func pinchBelowIntermediateMinimumSettlesAtMinimum() throws {
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        controller.viewport = CGSize(width: 1000, height: 800)
        controller.scrollOffset = controller.canvasOrigin
        let medium = try #require(CanvasZoom.ContentGeometry(frames: [CGRect(x: 0, y: 0, width: 1920, height: 920)]))
        controller.contentGeometry = medium
        let minimum = controller.minimumZoom
        #expect(minimum > CanvasZoom.range.lowerBound && minimum < 1)

        controller.pinchChanged(magnification: 0.1, startLocation: .zero)
        controller.pinchEnded(magnification: 0.1)
        #expect(controller.zoom == minimum)
    }

    @Test("O menu de zoom mostra o zoom real, mesmo abaixo do mínimo do mural")
    @MainActor
    func zoomMenuShowsTheRealZoomBelowTheMinimum() {
        let controller = controllerBelowMinimum()
        #expect(controller.minimumZoom == 1)
        #expect(controller.displayedZoom == 0.6, "o número continua mostrando o zoom real")
        // O valor pronto de 50 % fica abaixo do mínimo (100 %) e o menu o desabilita; o de 100 % continua valendo.
        #expect(ZoomToolbarMenu.isBelowMinimum(50, minimum: controller.minimumZoom))
        #expect(!ZoomToolbarMenu.isBelowMinimum(100, minimum: controller.minimumZoom))
    }

    @Test("A fronteira do mínimo tem tolerância contra resto de ponto flutuante")
    @MainActor
    func belowMinimumToleratesFloatingPointResidue() {
        #expect(!ZoomToolbarMenu.isBelowMinimum(100, minimum: 1.0000000000000002))
        #expect(!ZoomToolbarMenu.isBelowMinimum(50, minimum: 0.5))
        #expect(ZoomToolbarMenu.isBelowMinimum(50, minimum: 0.51))
        #expect(ZoomToolbarMenu.isBelowMinimum(75, minimum: 1.0000000000000002))
        #expect(!ZoomToolbarMenu.isBelowMinimum(50, minimum: nil))
    }

    @Test("A porcentagem do menu de zoom é escrita sem espaço")
    @MainActor
    func percentTextHasNoSpace() {
        #expect(!ZoomToolbarMenu.percentText(100).contains(" "))
        #expect(ZoomToolbarMenu.percentText(100).hasPrefix("100"))
    }

    @Test("Aplicar um zoom do menu avisa a mudança do mural uma vez")
    @MainActor
    func setZoomNotifiesWorkspaceOnce() {
        let controller = CanvasZoomController { changes, completion in
            changes()
            completion()
        }
        controller.viewport = CGSize(width: 800, height: 600)
        var notifications = 0
        controller.onWorkspaceChange = { _ in notifications += 1 }
        controller.setZoom(1.5)
        #expect(controller.zoom == 1.5)
        #expect(notifications == 1)
        // O mesmo valor de novo não muda nada e não avisa.
        controller.setZoom(1.5)
        #expect(notifications == 1)
    }

    @Test("Preparar saída persiste o alvo aceito, nunca a escala visual")
    @MainActor
    func prepareToLeaveConsolidatesTarget() {
        var completions: [() -> Void] = []
        let controller = CanvasZoomController { changes, completion in
            changes()
            completions.append(completion)
        }
        controller.viewport = CGSize(width: 800, height: 600)
        controller.scrollOffset = CGPoint(x: 120, y: 80)
        controller.pinchChanged(magnification: 1.5, startLocation: CGPoint(x: 240, y: 180))
        controller.pinchEnded(magnification: 1.5)

        let state = controller.prepareToLeave()

        #expect(controller.liveScale == 1)
        #expect(state.confirmedZoom == Double(controller.zoom))
        #expect(state.confirmedZoom > 1)
        completions[0]()
        #expect(controller.zoom == CGFloat(state.confirmedZoom))
    }

    @Test("Ajustar à janela inclui a tinta: um desenho longe dos cartões entra na caixa e puxa o centro")
    @MainActor
    func geometryIncludesTheInk() throws {
        let sticky = BoardItem(kind: .sticky, title: "Oi", position: BoardPoint(x: 0, y: 0), text: "Oi", stickyColor: .yellow)
        let line = InkStroke(
            points: [BoardPoint(x: 3_000, y: 2_000), BoardPoint(x: 3_400, y: 2_000)], width: 4, color: .black, tool: .pen
        ).normalized()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralZoom-\(UUID().uuidString)")
        let model = BoardModel(
            board: Board(items: [sticky], ink: [line]), store: BoardStore(directory: directory), persistence: .deferred)

        let cards = try #require(CanvasZoom.geometry(items: model.rootItems, freeTexts: model.freeTexts))
        let all = try #require(CanvasZoom.geometry(of: model))
        #expect(cards.bounds.maxX < 200)
        #expect(all.bounds.maxX == 3_402 && all.bounds.maxY == 2_002, "a caixa vai até a ponta do traço: \(all.bounds)")
        #expect(all.center.x > cards.center.x)
        let viewport = CGSize(width: 1_000, height: 700)
        #expect(all.fitting(in: viewport) < cards.fitting(in: viewport), "para caber o desenho, o zoom diminui")

        // Só tinta, sem cartões: ainda há o que ajustar.
        let inkOnly = BoardModel(board: Board(ink: [line]), store: BoardStore(directory: directory), persistence: .deferred)
        #expect(CanvasZoom.geometry(of: inkOnly) != nil)
    }
}
