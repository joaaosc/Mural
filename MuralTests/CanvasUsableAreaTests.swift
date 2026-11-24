import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

/// O mural rola por baixo da barra da janela e da lista de murais, que o `ScrollView` recebe como recuos. Medido no app em 07/11:
/// recuo de cima 52, área inteira (`visibleRect`) 999 × 800, área útil (`containerSize`) 999 × 748, e o quadro do `ScrollView` — onde
/// a pinça e o soltar medem — começando no canto da área útil. Centralizar, enquadrar, o minimapa, o lugar de cartão novo e a
/// restauração valem na área útil; a área sintética depois de rolar por código tem o tamanho inteiro, como a do `ScrollGeometry`.
@Suite("Mural com a barra da janela e a lista por cima")
@MainActor
struct CanvasUsableAreaTests {
    /// A lista de murais (240 pt) à esquerda e a barra da janela (52 pt) em cima.
    private let insets = EdgeInsets(top: 52, leading: 240, bottom: 0, trailing: 0)
    private let usable = CGSize(width: 1_000, height: 748)
    private let whole = CGSize(width: 1_240, height: 800)
    private let contentSize = CGSize(width: 20_000, height: 15_000)
    private let origin = CanvasZoom.origin
    private var scrolled: CGPoint { CGPoint(x: origin.x + 500, y: origin.y + 300) }

    private func metrics(offset: CGPoint) -> CanvasScrollMetrics {
        CanvasScrollMetrics(
            contentOffset: offset, containerSize: usable, contentSize: contentSize, contentInsets: insets,
            visibleRect: CGRect(origin: offset, size: whole))
    }

    /// O ponto do mural sob `location`, medido no quadro do `ScrollView` (que começa no canto da área útil).
    private func muralPoint(under location: CGPoint, offset: CGPoint, zoom: CGFloat) -> CGPoint {
        CGPoint(
            x: (offset.x + insets.leading + location.x - origin.x) / zoom,
            y: (offset.y + insets.top + location.y - origin.y) / zoom)
    }

    private func usableCenter(offset: CGPoint, zoom: CGFloat) -> CGPoint {
        muralPoint(under: CGPoint(x: usable.width / 2, y: usable.height / 2), offset: offset, zoom: zoom)
    }

    /// A área útil em pontos do mural, como o minimapa a mostra.
    private func usableMuralRect(offset: CGPoint, zoom: CGFloat) -> CGRect {
        let corner = muralPoint(under: .zero, offset: offset, zoom: zoom)
        return CGRect(x: corner.x, y: corner.y, width: usable.width / zoom, height: usable.height / zoom)
    }

    private func close(_ lhs: CGPoint, _ rhs: CGPoint, tolerance: CGFloat = 0.01) -> Bool {
        abs(lhs.x - rhs.x) <= tolerance && abs(lhs.y - rhs.y) <= tolerance
    }

    private func close(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 0.01) -> Bool {
        close(lhs.origin, rhs.origin, tolerance: tolerance) && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }

    private func point(_ board: BoardPoint) -> CGPoint { CGPoint(x: board.x, y: board.y) }

    /// Guarda o fim do assentamento: o teste decide quando o zoom real é aplicado.
    @MainActor
    private final class SettleCapture {
        var completion: (() -> Void)?
    }

    /// O controlador já rolado até `offset`, com o minimapa na tela. Sem `capture`, o assentamento termina na hora.
    private func makeController(offset: CGPoint, capture: SettleCapture? = nil) -> CanvasZoomController {
        let controller = CanvasZoomController { changes, completion in
            changes()
            if let capture { capture.completion = completion } else { completion() }
        }
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: 1, anchor: .origin))
        controller.minimapViewport.activate()
        controller.apply(metrics(offset: offset))
        return controller
    }

    // MARK: Zoom e minimapa

    @Test("A pinça mantém parado o ponto entre os dedos, medido a partir do canto da área útil")
    func pinchKeepsThePointUnderTheFingers() {
        let controller = makeController(offset: scrolled)
        let fingers = CGPoint(x: 300, y: 200)
        let before = muralPoint(under: fingers, offset: scrolled, zoom: 1)

        controller.pinchChanged(magnification: 1.6, startLocation: fingers)
        #expect(close(controller.liveAnchor, CGPoint(x: scrolled.x + 240 + 300, y: scrolled.y + 52 + 200)))
        controller.pinchEnded(magnification: 1.6)

        #expect(controller.zoom == 1.6)
        #expect(close(muralPoint(under: fingers, offset: controller.scrollOffset, zoom: controller.zoom), before))
    }

    @Test("O minimapa mostra a área útil, o zoom real no fim da pinça não o faz saltar, e a área visível fica inteira")
    func minimapShowsTheUsableAreaThroughThePinch() {
        let capture = SettleCapture()
        let controller = makeController(offset: scrolled, capture: capture)
        #expect(close(controller.minimapViewport.rect, usableMuralRect(offset: scrolled, zoom: 1)))

        controller.pinchChanged(magnification: 1.5, startLocation: CGPoint(x: 300, y: 200))
        controller.pinchEnded(magnification: 1.5)
        let live = controller.minimapViewport.rect
        capture.completion?()

        // O minimapa só publica mudanças de 1 pt do mural ou mais: o retângulo vivo e o confirmado ficam dentro disso.
        #expect(close(controller.minimapViewport.rect, live, tolerance: 1))
        #expect(close(live, usableMuralRect(offset: controller.scrollOffset, zoom: 1.5), tolerance: 1))
        #expect(controller.visibleRect == CGRect(origin: controller.scrollOffset, size: whole))
    }

    @Test("Ajustar à janela põe o centro dos cartões no meio da área útil")
    func fitCentersOnTheUsableArea() throws {
        let controller = makeController(offset: scrolled)
        var published: CanvasWorkspaceState?
        controller.onWorkspaceChange = { published = $0 }
        let cards = CGRect(x: 100, y: 50, width: 1_920, height: 920)
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [cards])

        controller.fitToWindow()

        let center = CGPoint(x: cards.midX, y: cards.midY)
        #expect(close(usableCenter(offset: controller.scrollOffset, zoom: controller.zoom), center))
        #expect(controller.visibleRect == CGRect(origin: controller.scrollOffset, size: whole))
        #expect(close(point(try #require(published?.logicalCenter)), center))
    }

    @Test("Aproximar e o zoom do menu mantêm parado o centro da área útil")
    func zoomCommandsKeepTheUsableCenter() {
        let controller = makeController(offset: scrolled)
        let center = usableCenter(offset: scrolled, zoom: 1)

        controller.zoomIn()
        #expect(controller.zoom == 1.25)
        #expect(close(usableCenter(offset: controller.scrollOffset, zoom: 1.25), center))

        controller.setZoom(2)
        #expect(controller.zoom == 2)
        #expect(close(usableCenter(offset: controller.scrollOffset, zoom: 2), center))
    }

    @Test("O clique no minimapa leva o centro da área útil ao ponto, e o pedido para no começo do mural com os recuos")
    func minimapClickCentersTheUsableArea() throws {
        let controller = makeController(offset: scrolled)
        let target = CGPoint(x: 1_500, y: 900)

        controller.scroll(toCenter: target)
        let request = try #require(controller.scrollRequest)
        #expect(close(usableCenter(offset: request.point, zoom: 1), target))
        #expect(controller.visibleRect == CGRect(origin: request.point, size: whole))
        #expect(close(controller.minimapViewport.rect, usableMuralRect(offset: request.point, zoom: 1)))

        controller.scroll(toCenter: CGPoint(x: -90_000, y: -90_000))
        #expect(controller.scrollRequest?.point == CGPoint(x: -240, y: -52))
    }

    @Test("O arrasto da mão vai do começo, com os recuos, até o fim do mural, e a área visível fica inteira")
    func panIsClampedToTheReachableOffsets() {
        let controller = makeController(offset: scrolled)
        controller.pan(CGSize(width: 90_000, height: 90_000))
        #expect(controller.scrollOffset == CGPoint(x: -240, y: -52))
        #expect(controller.visibleRect == CGRect(origin: CGPoint(x: -240, y: -52), size: whole))
        controller.pan(nil)

        controller.pan(CGSize(width: -90_000, height: -90_000))
        // No fim, a borda do conteúdo encosta na borda da área inteira (não há recuo à direita nem embaixo).
        #expect(controller.scrollOffset == CGPoint(x: contentSize.width - whole.width, y: contentSize.height - whole.height))
        controller.pan(nil)
    }

    @Test("Revelar um resultado da busca põe o cartão no meio da área útil")
    func revealCentersOnTheUsableArea() {
        let center = CGPoint(x: 1_200, y: 800)
        let offset = CanvasWorkspaceMath.targetOffset(centering: center, zoom: 1.25, origin: origin, in: metrics(offset: scrolled))
        #expect(close(usableCenter(offset: offset, zoom: 1.25), center))
    }

    // MARK: Sessão

    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralUsableArea-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func drive(_ session: BoardWindowSession, _ metrics: CanvasScrollMetrics) {
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
    }

    /// Um mural novo, já com a posição restaurada: a geometria vai até onde a restauração pedir.
    private func makeReadySession(in directory: URL, named name: String) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(route: try await library.createNamedBoard(name), registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .seconds(60)
        await session.load()
        drive(session, metrics(offset: origin))
        for _ in 0..<3 where session.restorationPhase != .ready {
            drive(session, metrics(offset: session.restoreTarget ?? origin))
        }
        #expect(session.restorationPhase == .ready)
        return session
    }

    @Test("Um mural novo abre no começo, com a origem dos cartões no canto da área útil, e grava isso como o começo")
    func newBoardOpensAtTheUsableCorner() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeReadySession(in: directory, named: "Começo")

        #expect(session.restoreTarget == CGPoint(x: origin.x - 240, y: origin.y - 52))
        #expect(session.zoom.confirmedWorkspace().isAtOrigin)
        await session.handleWindowWillClose()
    }

    @Test("Mural vazio cuja 1ª geometria chega sem recuos e a 2ª com eles abre no canto da área útil, gravado como o começo")
    func emptyBoardFollowsTheInsetsOfTheSecondGeometry() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Recuo tardio"), registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .seconds(60)
        await session.load()

        // A sequência medida em 07/11: a 1ª geometria vem com deslocamento (0, 0) e sem recuos; a 2ª, 15–25 ms depois, já com a
        // barra e a lista (aqui, já na rolagem que a 1ª pediu).
        drive(session, CanvasScrollMetrics(contentOffset: .zero, containerSize: usable, contentSize: contentSize))
        let first = try #require(session.restoreTarget)
        drive(session, metrics(offset: first))
        for _ in 0..<2 where session.restorationPhase != .ready {
            drive(session, metrics(offset: session.restoreTarget ?? first))
        }

        #expect(session.restoreTarget == CGPoint(x: origin.x - 240, y: origin.y - 52))
        #expect(session.restorationPhase == .ready)
        #expect(session.zoom.confirmedWorkspace().isAtOrigin)
        await session.handleWindowWillClose()
    }

    @Test("Gravar e reabrir volta ao mesmo centro da área útil")
    func restorationRoundTripsTheUsableCenter() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeReadySession(in: directory, named: "Ida e volta")

        drive(session, metrics(offset: scrolled))
        session.suspendPresentation()
        let saved = point(try #require(session.workspace.canvas.logicalCenter))
        #expect(close(saved, usableCenter(offset: scrolled, zoom: 1), tolerance: 1))

        session.resumePresentation()
        drive(session, metrics(offset: origin))
        let target = try #require(session.restoreTarget)
        #expect(close(usableCenter(offset: target, zoom: session.zoom.zoom), saved, tolerance: 1))
        drive(session, metrics(offset: target))
        #expect(session.restorationPhase == .ready)
        await session.handleWindowWillClose()
    }

    @Test("Reabrir um mural gravado no começo, com todo o conteúdo antes da origem, centraliza no conteúdo")
    func reopeningWithContentOnlyBeforeTheOriginCentersOnIt() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Antes da origem")
        let first = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        first.restorationTimeout = .seconds(60)
        await first.load()
        drive(first, metrics(offset: origin))
        for _ in 0..<3 where first.restorationPhase != .ready {
            drive(first, metrics(offset: first.restoreTarget ?? origin))
        }
        let model = try #require(first.model)
        let card = try #require(model.importText("Longe", as: .text))
        model.arrange([card.id: BoardPoint(x: -1_500, y: -1_500)])
        await first.handleWindowWillClose()

        let second = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        second.restorationTimeout = .seconds(60)
        await second.load()
        #expect(second.workspace.contentRevision > 0 && second.workspace.canvas.isAtOrigin, "pré-condição do cenário")
        drive(second, metrics(offset: origin))
        let target = try #require(second.restoreTarget)
        let center = usableCenter(offset: target, zoom: second.zoom.zoom)
        #expect(abs(center.x - -1_450) < 200 && abs(center.y - -1_450) < 200, "a vista cai sobre o cartão, não numa tela vazia")
        await second.handleWindowWillClose()
    }

    @Test("Cartão novo nasce no meio da área útil que a barra de criar deixa livre, e o soltar mede a partir do canto dela")
    func newCardsAndDropsUseTheUsableArea() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeReadySession(in: directory, named: "Cartão novo")

        drive(session, metrics(offset: scrolled))
        let center = usableCenter(offset: scrolled, zoom: 1)
        let aboveBar = CGPoint(x: center.x, y: center.y - MinimapOverlay.creationBarClearance / 2)
        #expect(close(point(try #require(session.visibleBoardAnchor)), aboveBar))
        let drop = CGPoint(x: 10, y: 20)
        #expect(close(point(session.dropAnchor(localPoint: drop)), muralPoint(under: drop, offset: scrolled, zoom: 1)))
        await session.handleWindowWillClose()
    }
}
