import CoreGraphics
import Foundation
import MuralKit
import MuralSearch
import SwiftUI
import Testing

@testable import Mural

/// A geometria do mural em grade: os recuos medidos em 07/11 (nenhum; a barra da janela, 52; a barra e a lista de murais, 52 + 240;
/// só a lista, 240) × zoom (0,5, 1 e 2) × rolagem (começo, meio e fim do alcance do `ScrollView`). Primeiro as contas puras de
/// `CanvasScrollMetrics` e `CanvasWorkspaceMath`; depois o controlador e a sessão, na mesma grade de recuos.
@Suite("Geometria do mural em grade: recuos × zoom × rolagem")
@MainActor
struct CanvasGeometryGridTests {
    nonisolated enum Insets: String, CaseIterable, CustomTestStringConvertible, Sendable {
        case none, toolbar, toolbarAndSidebar, sidebar

        var value: EdgeInsets {
            switch self {
            case .none: EdgeInsets()
            case .toolbar: EdgeInsets(top: 52, leading: 0, bottom: 0, trailing: 0)
            case .toolbarAndSidebar: EdgeInsets(top: 52, leading: 240, bottom: 0, trailing: 0)
            case .sidebar: EdgeInsets(top: 0, leading: 240, bottom: 0, trailing: 0)
            }
        }

        var testDescription: String { rawValue }
    }

    nonisolated enum Place: String, CaseIterable, Sendable {
        case start, middle, end
    }

    nonisolated struct Case: CustomTestStringConvertible, Sendable {
        let insets: Insets
        let zoom: CGFloat
        let place: Place

        var testDescription: String { "\(insets.rawValue), zoom \(zoom), \(place.rawValue)" }
    }

    nonisolated static let cases: [Case] = Insets.allCases.flatMap { insets in
        [0.5, 1, 2].flatMap { zoom in Place.allCases.map { Case(insets: insets, zoom: zoom, place: $0) } }
    }

    private let origin = CanvasZoom.origin
    private let container = CGSize(width: 1_000, height: 748)

    /// A área rolável que o canvas teria com cartões numa caixa de 3 000 × 2 000 e a margem de 240.
    private func contentSize(zoom: CGFloat) -> CGSize {
        CanvasZoom.Area(extent: CGSize(width: 3_000, height: 2_000), margin: 240, zoom: zoom).layout
    }

    /// O alcance do `ScrollView`, como fato geométrico e não como a conta do código. Medido no app em 07/11, com a lista à mostra
    /// (recuos 52 e 240, área inteira 1 240 × 800, área rolável 11 656 × 19 410): um pedido muito além do fim parou em (10 416,
    /// 18 610), onde a borda da área inteira encosta na do conteúdo (10 416 + 1 240 = 11 656); um muito antes do começo parou em
    /// (−240, −52), onde a origem do conteúdo fica no canto da área útil. Os dois iguais à previsão do controlador.
    private func atStart(_ metrics: CanvasScrollMetrics) -> Bool {
        metrics.usableRect.origin == .zero
    }

    private func atEnd(_ metrics: CanvasScrollMetrics) -> Bool {
        let insets = metrics.contentInsets
        return abs(metrics.visibleRect.maxX - (metrics.contentSize.width + insets.trailing)) < 0.001
            && abs(metrics.visibleRect.maxY - (metrics.contentSize.height + insets.bottom)) < 0.001
    }

    /// Dentro do alcance: a área útil não começa antes do conteúdo, e a inteira não passa do fim dele (mais os recuos do fim).
    private func inside(_ metrics: CanvasScrollMetrics) -> Bool {
        let insets = metrics.contentInsets
        return metrics.usableRect.minX >= -0.001 && metrics.usableRect.minY >= -0.001
            && metrics.visibleRect.maxX <= metrics.contentSize.width + insets.trailing + 0.001
            && metrics.visibleRect.maxY <= metrics.contentSize.height + insets.bottom + 0.001
    }

    private func metrics(_ insets: Insets, zoom: CGFloat, place: Place) -> CanvasScrollMetrics {
        let base = CanvasScrollMetrics(
            contentOffset: .zero, containerSize: container, contentSize: contentSize(zoom: zoom), contentInsets: insets.value)
        // O começo põe a origem do conteúdo no canto da área útil; o fim, a borda da área inteira na do conteúdo.
        let low = CGPoint(x: -insets.value.leading, y: -insets.value.top)
        let high = CGPoint(
            x: base.contentSize.width + insets.value.trailing - base.visibleRect.width,
            y: base.contentSize.height + insets.value.bottom - base.visibleRect.height)
        let offset =
            switch place {
            case .start: low
            case .middle: CGPoint(x: (low.x + high.x) / 2, y: (low.y + high.y) / 2)
            case .end: high
            }
        return base.scrolled(to: offset)
    }

    private func metrics(_ testCase: Case) -> CanvasScrollMetrics {
        metrics(testCase.insets, zoom: testCase.zoom, place: testCase.place)
    }

    private func close(_ lhs: CGPoint, _ rhs: CGPoint, tolerance: CGFloat = 0.001) -> Bool {
        abs(lhs.x - rhs.x) <= tolerance && abs(lhs.y - rhs.y) <= tolerance
    }

    private func close(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 0.001) -> Bool {
        close(lhs.origin, rhs.origin, tolerance: tolerance) && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }

    private func point(_ board: BoardPoint) -> CGPoint { CGPoint(x: board.x, y: board.y) }

    // MARK: Contas puras

    @Test("A área útil tem o tamanho do containerSize, fica dentro da inteira e começa depois dos recuos", arguments: cases)
    func usableAreaIsTheContainerInsideTheWholeArea(_ testCase: Case) {
        let geometry = metrics(testCase)
        let usable = geometry.usableRect
        #expect(usable.size == geometry.containerSize)
        #expect(geometry.visibleRect.contains(usable))
        #expect(
            usable.origin
                == CGPoint(
                    x: geometry.contentOffset.x + geometry.contentInsets.leading,
                    y: geometry.contentOffset.y + geometry.contentInsets.top))
    }

    @Test("Rolar por código preserva os tamanhos e os recuos", arguments: cases)
    func scrollingKeepsSizesAndInsets(_ testCase: Case) {
        let geometry = metrics(testCase)
        let target = CGPoint(x: geometry.contentOffset.x + 37, y: geometry.contentOffset.y - 12)
        let scrolled = geometry.scrolled(to: target)
        #expect(scrolled.contentOffset == target)
        #expect(scrolled.containerSize == geometry.containerSize)
        #expect(scrolled.contentSize == geometry.contentSize)
        #expect(scrolled.contentInsets == geometry.contentInsets)
        #expect(scrolled.visibleRect.size == geometry.visibleRect.size)
        #expect(scrolled.visibleRect.origin == target)
    }

    @Test("O limite não muda o que já está dentro e sempre devolve um ponto dentro do alcance", arguments: cases)
    func clampIsIdempotentAndInsideTheReach(_ testCase: Case) {
        let geometry = metrics(testCase)
        let probes = [
            CGPoint(x: -1e6, y: -1e6), CGPoint(x: 1e6, y: 1e6), geometry.contentOffset,
            CGPoint(x: geometry.contentOffset.x + 10, y: geometry.contentOffset.y - 10),
        ]
        for probe in probes {
            let clamped = geometry.clamped(probe)
            #expect(geometry.clamped(clamped) == clamped)
            #expect(inside(geometry.scrolled(to: clamped)))
        }
        #expect(geometry.clamped(geometry.contentOffset) == geometry.contentOffset)
    }

    @Test("O começo do mural está no alcance e põe a origem dos cartões no canto da área útil", arguments: cases)
    func startOffsetPutsTheOriginAtTheUsableCorner(_ testCase: Case) {
        let geometry = metrics(testCase)
        let start = geometry.startOffset(origin: origin)
        #expect(geometry.clamped(start) == start)
        #expect(geometry.scrolled(to: start).usableRect.origin == origin)
    }

    @Test("Centralizar um ponto o põe no meio da área útil", arguments: cases)
    func centeringPutsThePointInTheMiddle(_ testCase: Case) {
        let geometry = metrics(testCase)
        let point = CGPoint(x: origin.x + 1_500 * testCase.zoom, y: origin.y + 1_000 * testCase.zoom)
        let usable = geometry.scrolled(to: geometry.offset(centering: point)).usableRect
        #expect(close(CGPoint(x: usable.midX, y: usable.midY), point))
    }

    @Test("Ir até um centro e ler o centro de volta dá o mesmo ponto do mural quando o limite não age", arguments: cases)
    func targetOffsetRoundTrips(_ testCase: Case) {
        let geometry = metrics(testCase)
        let center = CGPoint(x: 1_500, y: 1_000)
        let target = CanvasWorkspaceMath.targetOffset(centering: center, zoom: testCase.zoom, origin: origin, in: geometry)
        // Bem dentro dos cartões: o limite não age.
        #expect(
            target == geometry.offset(centering: CGPoint(x: origin.x + center.x * testCase.zoom, y: origin.y + center.y * testCase.zoom)))
        let restored = CanvasWorkspaceMath.logicalCenter(of: geometry.scrolled(to: target), zoom: testCase.zoom, origin: origin)
        #expect(close(restored, center))
    }

    @Test("O pedido para nas duas pontas do alcance", arguments: cases)
    func targetOffsetStopsAtBothEnds(_ testCase: Case) {
        let geometry = metrics(testCase)
        let before = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: -1e6, y: -1e6), zoom: testCase.zoom, origin: origin, in: geometry)
        let after = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: 1e6, y: 1e6), zoom: testCase.zoom, origin: origin, in: geometry)
        #expect(atStart(geometry.scrolled(to: before)))
        #expect(atEnd(geometry.scrolled(to: after)))
    }

    @Test("O ponto sob uma posição local é o da área útil mais a posição", arguments: cases)
    func localPointsStartAtTheUsableCorner(_ testCase: Case) {
        let geometry = metrics(testCase)
        let local = CGPoint(x: 300, y: 200)
        let point = CanvasWorkspaceMath.logicalPoint(local: local, in: geometry, zoom: testCase.zoom, origin: origin)
        let usable = geometry.usableRect
        #expect(
            close(point, CGPoint(x: (usable.minX + 300 - origin.x) / testCase.zoom, y: (usable.minY + 200 - origin.y) / testCase.zoom)))
    }

    @Test("O ponto do scrollTo(point:) é o canto da área útil na rolagem pedida", arguments: cases)
    func scrollToPointIsTheUsableCorner(_ testCase: Case) {
        let geometry = metrics(testCase)
        let offset = CGPoint(x: geometry.contentOffset.x + 13, y: geometry.contentOffset.y - 7)
        #expect(geometry.scrollToPoint(reaching: offset) == geometry.scrolled(to: offset).usableRect.origin)
    }

    @Test("O ponto do scrollTo(point:) soma os recuos à rolagem, como medido no app em 07/11")
    func scrollToPointMatchesTheMeasurement() {
        // Pedir a rolagem de agora moveu o mural em −(recuos): com a lista à mostra, de (4 960; 9 067,5) para (4 720; 9 015,5); com
        // ela escondida, de (5 080; 9 067,5) para (5 080; 9 015,5). O ponto certo para parar onde está é a rolagem mais os recuos.
        let open = CanvasScrollMetrics(
            contentOffset: CGPoint(x: 4_960, y: 9_067.5), containerSize: CGSize(width: 1_000, height: 748),
            contentSize: CGSize(width: 11_656, height: 19_410), contentInsets: Insets.toolbarAndSidebar.value)
        #expect(open.scrollToPoint(reaching: open.contentOffset) == CGPoint(x: 5_200, y: 9_119.5))
        let closed = CanvasScrollMetrics(
            contentOffset: CGPoint(x: 5_080, y: 9_067.5), containerSize: CGSize(width: 1_240, height: 748),
            contentSize: CGSize(width: 11_656, height: 19_410), contentInsets: Insets.toolbar.value)
        #expect(closed.scrollToPoint(reaching: closed.contentOffset) == CGPoint(x: 5_080, y: 9_119.5))
    }

    // MARK: Controlador, na grade de recuos

    /// Guarda o fim do assentamento: o teste decide quando o zoom real é aplicado.
    @MainActor
    private final class SettleCapture {
        var completion: (() -> Void)?
    }

    private func makeController(_ insets: Insets, capture: SettleCapture? = nil) -> CanvasZoomController {
        let controller = CanvasZoomController { changes, completion in
            changes()
            if let capture { capture.completion = completion } else { completion() }
        }
        controller.configure(workspace: CanvasWorkspaceState(confirmedZoom: 1, logicalCenter: BoardPoint(x: 1_500, y: 1_000)))
        controller.minimapViewport.activate()
        controller.apply(metrics(insets, zoom: 1, place: .middle))
        return controller
    }

    private func usableCenter(_ controller: CanvasZoomController) -> CGPoint {
        CanvasWorkspaceMath.logicalCenter(of: controller.metrics, zoom: controller.zoom, origin: origin)
    }

    @Test("A pinça e o zoom real mantêm parado o ponto sob os dedos", arguments: Insets.allCases)
    func pinchKeepsThePointUnderTheFingers(_ insets: Insets) {
        let controller = makeController(insets)
        let fingers = CGPoint(x: 300, y: 200)
        let before = CanvasWorkspaceMath.logicalPoint(local: fingers, in: controller.metrics, zoom: 1, origin: origin)

        controller.pinchChanged(magnification: 1.6, startLocation: fingers)
        controller.pinchEnded(magnification: 1.6)

        #expect(controller.zoom == 1.6)
        #expect(close(CanvasWorkspaceMath.logicalPoint(local: fingers, in: controller.metrics, zoom: 1.6, origin: origin), before))
    }

    @Test("Ajustar à janela põe o centro dos cartões no meio da área útil", arguments: Insets.allCases)
    func fitCentersTheContent(_ insets: Insets) throws {
        let controller = makeController(insets)
        let cards = try #require(CanvasZoom.ContentGeometry(frames: [CGRect(x: 1_000, y: 600, width: 1_200, height: 900)]))
        controller.contentGeometry = cards

        controller.fitToWindow()

        #expect(close(usableCenter(controller), cards.center))
    }

    @Test("⌘+, ⌘− e o zoom do menu mantêm parado o centro da área útil", arguments: Insets.allCases)
    func zoomCommandsKeepTheUsableCenter(_ insets: Insets) {
        let controller = makeController(insets)
        let center = usableCenter(controller)

        controller.zoomIn()
        #expect(close(usableCenter(controller), center))
        controller.zoomOut()
        #expect(close(usableCenter(controller), center))
        controller.setZoom(1.7)
        #expect(controller.zoom == 1.7)
        #expect(close(usableCenter(controller), center))
    }

    @Test("Afastar com os cartões centralizados termina onde o zoom real os põe", arguments: Insets.allCases)
    func centeredSettleEndsWhereTheCommitPuts(_ insets: Insets) {
        let capture = SettleCapture()
        let controller = makeController(insets, capture: capture)
        controller.contentGeometry = CanvasZoom.ContentGeometry(frames: [CGRect(x: 1_000, y: 600, width: 1_200, height: 900)])

        controller.zoomOut()
        // O último quadro da escala visual, em pontos do mural, antes do zoom real.
        let live = CanvasZoom.liveVisibleRect(
            controller.usableRect, anchor: controller.liveAnchor, scale: controller.liveScale,
            translation: controller.liveTranslation)
        let liveMural = CanvasRenderCulling.logicalVisibleRect(live.offsetBy(dx: -origin.x, dy: -origin.y), zoom: controller.zoom)
        capture.completion?()

        let committed = CanvasRenderCulling.logicalVisibleRect(
            controller.usableRect.offsetBy(dx: -origin.x, dy: -origin.y), zoom: controller.zoom)
        #expect(controller.zoom < 1)
        #expect(close(liveMural, committed))
    }

    @Test("O clique no minimapa leva o centro da área útil ao ponto", arguments: Insets.allCases)
    func minimapClickCentersTheUsableArea(_ insets: Insets) {
        let controller = makeController(insets)
        controller.scroll(toCenter: CGPoint(x: 1_800, y: 700))
        #expect(close(usableCenter(controller), CGPoint(x: 1_800, y: 700)))
        #expect(controller.scrollRequest?.point == controller.scrollOffset)
    }

    @Test("O arrasto da mão para nas duas pontas do alcance", arguments: Insets.allCases)
    func panStopsAtTheReach(_ insets: Insets) {
        let controller = makeController(insets)
        controller.pan(CGSize(width: 1e6, height: 1e6))
        #expect(atStart(controller.metrics))
        controller.pan(nil)
        controller.pan(CGSize(width: -1e6, height: -1e6))
        #expect(atEnd(controller.metrics))
        controller.pan(nil)
    }

    @Test("Sair no meio do assentamento aplica o zoom pedido com o ponto sob os dedos parado", arguments: Insets.allCases)
    func prepareToLeaveMidSettleCommits(_ insets: Insets) throws {
        let capture = SettleCapture()
        let controller = makeController(insets, capture: capture)
        let fingers = CGPoint(x: 640, y: 120)
        let before = CanvasWorkspaceMath.logicalPoint(local: fingers, in: controller.metrics, zoom: 1, origin: origin)
        controller.pinchChanged(magnification: 1.5, startLocation: fingers)
        controller.pinchEnded(magnification: 1.5)

        let state = controller.prepareToLeave()

        #expect(controller.liveScale == 1)
        #expect(controller.zoom == 1.5)
        #expect(close(CanvasWorkspaceMath.logicalPoint(local: fingers, in: controller.metrics, zoom: 1.5, origin: origin), before))
        #expect(close(point(try #require(state.logicalCenter)), usableCenter(controller)))
        // O fim atrasado do assentamento não faz mais nada.
        let offset = controller.scrollOffset
        capture.completion?()
        #expect(controller.scrollOffset == offset)
    }

    // MARK: Sessão, na grade de recuos

    private func makeLibrary(with board: Board) async throws -> (BoardLibrary, BoardRoute, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GeometryGrid-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Grade")
        var snapshot = try #require(try await library.open(route))
        snapshot.board = board
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)
        return (library, route, directory)
    }

    private func drive(_ session: BoardWindowSession, _ metrics: CanvasScrollMetrics) {
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
    }

    @Test("Cartão novo, soltar, revelar e a ida e volta da restauração valem na área útil", arguments: Insets.allCases)
    func sessionUsesTheUsableArea(_ insets: Insets) async throws {
        let sticky = BoardItem(kind: .sticky, title: "Aqui", position: BoardPoint(x: 1_500, y: 900))
        let (library, route, directory) = try await makeLibrary(with: Board(items: [sticky]))
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .seconds(60)
        await session.load()
        let opened = metrics(insets, zoom: 1, place: .start).scrolled(to: origin)
        drive(session, opened)
        for _ in 0..<3 where session.restorationPhase != .ready {
            drive(session, opened.scrolled(to: session.restoreTarget ?? origin))
        }
        #expect(session.restorationPhase == .ready)
        // Mural novo: abre no começo, com a origem dos cartões no canto da área útil.
        #expect(session.restoreTarget == opened.startOffset(origin: origin))

        let middle = metrics(insets, zoom: 1, place: .middle)
        drive(session, middle)
        let anchor = point(try #require(session.visibleBoardAnchor))
        // O meio da área útil, meia barra de criar acima.
        let center = CanvasWorkspaceMath.logicalCenter(of: middle, zoom: 1, origin: origin)
        #expect(close(anchor, CGPoint(x: center.x, y: center.y - MinimapOverlay.creationBarClearance / 2)))
        let drop = CGPoint(x: 25, y: 40)
        #expect(
            close(
                point(session.dropAnchor(localPoint: drop)),
                CanvasWorkspaceMath.logicalPoint(local: drop, in: middle, zoom: 1, origin: origin)))

        let documents = SearchDocument.documents(
            for: try #require(session.model?.board), boardID: session.boardID, boardName: "Grade", updatedAt: .now)
        let document = try #require(documents.first { $0.id == .item(session.boardID, sticky.id) })
        #expect(session.reveal(document) == false)
        let revealed = CanvasWorkspaceMath.logicalCenter(of: session.zoom.metrics, zoom: 1, origin: origin)
        #expect(close(revealed, SearchReveal.logicalCenter(of: sticky)))

        session.suspendPresentation()
        let saved = point(try #require(session.workspace.canvas.logicalCenter))
        #expect(close(saved, revealed))
        session.resumePresentation()
        drive(session, opened)
        let target = try #require(session.restoreTarget)
        #expect(close(CanvasWorkspaceMath.logicalCenter(of: opened.scrolled(to: target), zoom: 1, origin: origin), saved))
        drive(session, opened.scrolled(to: target))
        #expect(session.restorationPhase == .ready)
        await session.handleWindowWillClose()
    }
}
