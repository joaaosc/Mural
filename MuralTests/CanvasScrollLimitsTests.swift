import CoreGraphics
import Foundation
import MuralKit
import MuralSearch
import SwiftUI
import Testing

@testable import Mural

/// Toda rolagem pedida por código para onde o `ScrollView` consegue ir: o fim de uma animação (ajustar à janela, assentamento da
/// pinça e do ⌘−) é o lugar onde o mural vai parar, sem salto no fim, e o estado do controlador é esse lugar desde já. Com a folga de
/// 4 096 pt de tela em volta dos cartões, o limite só age nas pontas: aqui as geometrias são montadas para chegar nelas.
@Suite("Limites da rolagem pedida por código")
@MainActor
struct CanvasScrollLimitsTests {
    private let origin = CanvasZoom.origin
    private let container = CGSize(width: 1_000, height: 800)
    /// Cartões numa caixa de 1 000 × 1 000 com a margem de 240: a área rolável que o canvas teria em cada zoom.
    private func layout(zoom: CGFloat) -> CGSize {
        CanvasZoom.Area(extent: CGSize(width: 1_000, height: 1_000), margin: 240, zoom: zoom).layout
    }

    /// Guarda o fim do assentamento: o teste decide quando o zoom real é aplicado.
    @MainActor
    private final class SettleCapture {
        var completion: (() -> Void)?
    }

    private func makeController(
        offset: CGPoint, contentSize: CGSize, insets: EdgeInsets = EdgeInsets(), capture: SettleCapture? = nil
    ) -> CanvasZoomController {
        let controller = CanvasZoomController { changes, completion in
            changes()
            if let capture { capture.completion = completion } else { completion() }
        }
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: 1, logicalCenter: BoardPoint(x: 0, y: 0)))
        controller.minimapViewport.activate()
        controller.apply(
            CanvasScrollMetrics(contentOffset: offset, containerSize: container, contentSize: contentSize, contentInsets: insets))
        return controller
    }

    private func close(_ lhs: CGPoint?, _ rhs: CGPoint, tolerance: CGFloat = 0.01) -> Bool {
        guard let lhs else { return false }
        return abs(lhs.x - rhs.x) <= tolerance && abs(lhs.y - rhs.y) <= tolerance
    }

    private func close(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat) -> Bool {
        close(lhs.origin, rhs.origin, tolerance: tolerance) && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }

    @Test("Ajustar à janela para no fim da área rolável do zoom novo, onde o ScrollView vai parar")
    func fitStopsAtTheEndOfTheContent() {
        let controller = makeController(offset: CGPoint(x: 100, y: 100), contentSize: layout(zoom: 1))
        // Cartões além do fim da área rolável: o centro deles não chega ao meio da janela.
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [CGRect(x: 5_000, y: 5_000, width: 1_000, height: 800)])

        controller.fitToWindow()

        let zoom = controller.zoom
        let end = CGPoint(x: layout(zoom: zoom).width - container.width, y: layout(zoom: zoom).height - container.height)
        #expect(close(controller.scrollRequest?.point, end))
        #expect(close(controller.scrollOffset, end))
    }

    @Test("⌘− com os cartões centralizados assenta no fim da área rolável, e o retângulo vivo do minimapa termina onde o zoom real o põe")
    func zoomOutSettlesInsideTheContent() {
        let capture = SettleCapture()
        let controller = makeController(offset: CGPoint(x: 100, y: 100), contentSize: layout(zoom: 1), capture: capture)
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [CGRect(x: 6_000, y: 6_000, width: 1_000, height: 800)])

        controller.zoomOut()
        let live = controller.minimapViewport.rect
        capture.completion?()

        let zoom = controller.zoom
        #expect(zoom < 1)
        let end = CGPoint(x: layout(zoom: zoom).width - container.width, y: layout(zoom: zoom).height - container.height)
        #expect(close(controller.scrollOffset, end))
        #expect(close(controller.minimapViewport.rect, live, tolerance: 1))
    }

    @Test("Aproximar no começo da folga, com a barra e a lista por cima, para no começo do alcance do ScrollView sem salto no fim")
    func pinchAtTheStartStopsAtTheStart() {
        let capture = SettleCapture()
        let insets = EdgeInsets(top: 52, leading: 240, bottom: 0, trailing: 0)
        let start = CGPoint(x: -240, y: -52)
        let controller = makeController(offset: start, contentSize: layout(zoom: 1), insets: insets, capture: capture)

        controller.pinchChanged(magnification: 2, startLocation: CGPoint(x: 100, y: 100))
        controller.pinchEnded(magnification: 2)
        let live = controller.minimapViewport.rect
        capture.completion?()

        #expect(controller.zoom == 2)
        #expect(close(controller.scrollOffset, start))
        #expect(close(controller.minimapViewport.rect, live, tolerance: 1))
    }

    @Test("Sem a área rolável medida, o arrasto da mão só para no começo")
    func panWithoutContentSizeOnlyStopsAtTheStart() {
        let controller = makeController(offset: CGPoint(x: 500, y: 300), contentSize: .zero)
        controller.pan(CGSize(width: -100, height: -50))
        #expect(close(controller.scrollOffset, CGPoint(x: 600, y: 350)))
        controller.pan(nil)

        controller.pan(CGSize(width: 9_000, height: 9_000))
        #expect(close(controller.scrollOffset, .zero))
        controller.pan(nil)
    }

    @Test("Sem a área rolável medida, o clique no minimapa também para no começo do mural")
    func minimapClickWithoutContentSizeStopsAtTheStart() {
        let controller = makeController(offset: CGPoint(x: 5_000, y: 5_000), contentSize: .zero)
        controller.scroll(toCenter: CGPoint(x: -90_000, y: -90_000))
        #expect(controller.scrollRequest?.point == .zero)
    }

    @Test("A geometria real que não andou corrige a rolagem prevista por código, mesmo igual à geometria real anterior")
    func realGeometryOverridesTheScrollPrediction() {
        let controller = makeController(offset: CGPoint(x: 5_000, y: 5_000), contentSize: layout(zoom: 1))
        let real = controller.metrics
        controller.scroll(toCenter: CGPoint(x: 2_000, y: 1_500))
        #expect(controller.scrollOffset != real.contentOffset)

        // O `ScrollView` não chegou ao pedido e relata de novo a mesma geometria de antes.
        controller.apply(real)
        #expect(controller.scrollOffset == real.contentOffset)
    }

    @Test("Mostrar a lista com o mural no começo: as duas geometrias do quadro mantêm o começo e não pedem rolagem")
    func showingTheSidebarKeepsTheStart() {
        let controller = CanvasZoomController()
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: 1, anchor: .origin))
        let before = controller.scrollRequest
        let top = EdgeInsets(top: 52, leading: 0, bottom: 0, trailing: 0)
        let atStart = CGPoint(x: origin.x, y: origin.y - 52)
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: atStart, containerSize: CGSize(width: 1_240, height: 748), contentSize: layout(zoom: 1), contentInsets: top))
        // Medido em 07/11: a primeira geometria do quadro traz a janela útil nova com o recuo velho; a segunda, o recuo novo com o
        // deslocamento acompanhando (o `ScrollView` mantém deslocamento + recuo da esquerda).
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: atStart, containerSize: CGSize(width: 999, height: 748), contentSize: layout(zoom: 1), contentInsets: top))
        #expect(controller.confirmedWorkspace().isAtOrigin)
        controller.apply(
            CanvasScrollMetrics(
                contentOffset: CGPoint(x: atStart.x - 241, y: atStart.y), containerSize: CGSize(width: 999, height: 748),
                contentSize: layout(zoom: 1), contentInsets: EdgeInsets(top: 52, leading: 241, bottom: 0, trailing: 0)))
        #expect(controller.confirmedWorkspace().isAtOrigin)
        #expect(controller.scrollRequest == before)
    }

    @Test("O post-it novo da página da pasta nasce no meio da área útil, não da área sob a lista de murais")
    func newStickyInAFolderPageUsesTheUsableArea() {
        // A página da pasta passa por baixo da barra (recuo de cima 0) e começa à direita da lista (recuo de 241).
        let metrics = CanvasScrollMetrics(
            contentOffset: CGPoint(x: -241, y: 0), containerSize: CGSize(width: 999, height: 800),
            contentSize: CGSize(width: 999, height: 3_000), contentInsets: EdgeInsets(top: 0, leading: 241, bottom: 0, trailing: 0))
        let area = CGRect(x: 104, y: 70, width: 831, height: 2_000)
        let rect = StickyPlacement.visibleRectForNewSticky(in: metrics, area: area)
        let frame = StickyPlacement.frame(for: CGPoint(x: rect.midX, y: rect.midY), width: area.width)
            .offsetBy(dx: area.minX, dy: area.minY)
        #expect(frame.midX == 499.5)
        #expect(frame.midY == 400)
    }

    // MARK: Revelar

    private func makeLibrary(with board: Board) async throws -> (BoardLibrary, BoardRoute, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScrollLimits-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Limites")
        var snapshot = try #require(try await library.open(route))
        snapshot.board = board
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)
        return (library, route, directory)
    }

    @Test("Revelar um cartão no fim do mural para onde o ScrollView consegue ir, e o estado do mural já é esse lugar")
    func revealStopsAtTheEndOfTheContent() async throws {
        let sticky = BoardItem(kind: .sticky, title: "Longe", position: BoardPoint(x: 11_000, y: 11_000))
        let (library, route, directory) = try await makeLibrary(with: Board(items: [sticky]))
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .seconds(60)
        await session.load()
        let content = CGSize(width: 12_000, height: 12_000)
        let viewport = CGSize(width: 900, height: 700)
        session.restoreCanvas(
            boardID: session.boardID, generation: session.presentationGeneration,
            metrics: CanvasScrollMetrics(contentOffset: origin, containerSize: viewport, contentSize: content))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(
                boardID: session.boardID, generation: session.presentationGeneration,
                metrics: CanvasScrollMetrics(
                    contentOffset: session.restoreTarget ?? origin, containerSize: viewport, contentSize: content))
        }
        #expect(session.restorationPhase == .ready)
        let documents = SearchDocument.documents(
            for: try #require(session.model?.board), boardID: session.boardID, boardName: "Limites", updatedAt: .now)
        let document = try #require(documents.first { $0.id == .item(session.boardID, sticky.id) })

        #expect(session.reveal(document) == false)

        let end = CGPoint(x: content.width - viewport.width, y: content.height - viewport.height)
        #expect(close(session.zoom.scrollRequest?.point, end))
        #expect(close(session.zoom.scrollOffset, end))
        await session.handleWindowWillClose()
    }
}
