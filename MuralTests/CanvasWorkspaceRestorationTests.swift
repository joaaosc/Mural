import CoreGraphics
import Foundation
import MuralKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Restauração do canvas")
@MainActor
struct CanvasWorkspaceRestorationTests {
    private let boardID = BoardID(rawValue: UUID())

    @Test("Callbacks de mural e geração antigos são ignorados")
    func staleCallbacksAreIgnored() {
        var machine = CanvasRestorationStateMachine()
        let token = CanvasRestorationToken(boardID: boardID, generation: 7)
        let stale = CanvasRestorationToken(boardID: BoardID(), generation: 6)
        machine.begin(token)

        let staleZoom = machine.applyZoom(for: stale)
        #expect(staleZoom == false)
        #expect(machine.phase == .awaitingLayout)
        let appliedZoom = machine.applyZoom(for: token)
        #expect(appliedZoom)
        let appliedPosition = machine.applyPosition(for: token)
        #expect(appliedPosition)
        let staleReady = machine.confirmReady(for: stale)
        #expect(staleReady == false)
        #expect(machine.phase == .applyingPosition)
        let ready = machine.confirmReady(for: token)
        #expect(ready)
        #expect(machine.acceptsPersistence)
    }

    @Test("Centro lógico preserva o viewport com tolerância de um ponto")
    func centerRoundTrip() {
        let center = CGPoint(x: 920, y: 540)
        let zoom: CGFloat = 1.25
        let metrics = CanvasScrollMetrics(
            contentOffset: .zero, containerSize: CGSize(width: 800, height: 600), contentSize: CGSize(width: 2_800, height: 2_200))
        let offset = CanvasWorkspaceMath.targetOffset(centering: center, zoom: zoom, in: metrics)
        let restored = CanvasWorkspaceMath.logicalCenter(of: metrics.scrolled(to: offset), zoom: zoom)

        #expect(abs(restored.x - center.x) <= 1)
        #expect(abs(restored.y - center.y) <= 1)
    }

    @Test("Resize usa centro lógico e limita ao alcance real")
    func resizeClampsToReachableContent() {
        let metrics = CanvasScrollMetrics(
            contentOffset: .zero, containerSize: CGSize(width: 900, height: 700), contentSize: CGSize(width: 1_200, height: 900))
        let offset = CanvasWorkspaceMath.targetOffset(centering: CGPoint(x: 10_000, y: 10_000), zoom: 1, in: metrics)

        #expect(offset == CGPoint(x: 300, y: 200))
    }

    @Test("Insets entram no centro lógico e no intervalo alcançável")
    func insetsRoundTrip() {
        let center = CGPoint(x: 1_200, y: 980)
        let metrics = CanvasScrollMetrics(
            contentOffset: .zero, containerSize: CGSize(width: 900, height: 700), contentSize: CGSize(width: 3_400, height: 2_800),
            contentInsets: EdgeInsets(top: 20, leading: 24, bottom: 32, trailing: 40))
        let offset = CanvasWorkspaceMath.targetOffset(centering: center, zoom: 1.1, in: metrics)
        let restored = CanvasWorkspaceMath.logicalCenter(of: metrics.scrolled(to: offset), zoom: 1.1)

        #expect(abs(restored.x - center.x) <= 1)
        #expect(abs(restored.y - center.y) <= 1)
    }

    @Test("A área útil preserva o centro com offset negativo e insets assimétricos, e o alcance vai dos recuos ao fim do conteúdo")
    func visibleRectUsesDocumentedGeometry() {
        // A geometria medida em 07/11: `visibleRect` é a área útil (`containerSize`) mais os recuos.
        let metrics = CanvasScrollMetrics(
            contentOffset: CGPoint(x: -24, y: -20),
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 3_400, height: 2_800),
            contentInsets: EdgeInsets(top: 20, leading: 24, bottom: 32, trailing: 40))
        #expect(metrics.visibleRect == CGRect(x: -24, y: -20, width: 964, height: 752))
        #expect(CanvasWorkspaceMath.logicalCenter(of: metrics, zoom: 1.25) == CGPoint(x: 360, y: 280))
        #expect(CanvasWorkspaceMath.targetOffset(centering: CGPoint(x: -100, y: -100), zoom: 1, in: metrics) == CGPoint(x: -24, y: -20))
        // No fim, a borda do conteúdo encosta na da área inteira: 3 400 − 900 − 24 e 2 800 − 700 − 20.
        #expect(
            CanvasWorkspaceMath.targetOffset(centering: CGPoint(x: 10_000, y: 10_000), zoom: 1, in: metrics)
                == CGPoint(x: 2_476, y: 2_080))
    }

    @Test("Ponto de drop respeita rolagem e zoom")
    func dropPointUsesVisibleOriginAndZoom() {
        let metrics = CanvasScrollMetrics(
            contentOffset: CGPoint(x: 900, y: 420), containerSize: CGSize(width: 800, height: 600), contentSize: .zero)
        let point = CanvasWorkspaceMath.logicalPoint(local: CGPoint(x: 300, y: 180), in: metrics, zoom: 1.5)

        #expect(point == CGPoint(x: 800, y: 400))
    }

    @Test("Cem ciclos não acumulam drift")
    func repeatedCaptureRestoreDoesNotDrift() {
        let metrics = CanvasScrollMetrics(
            contentOffset: .zero, containerSize: CGSize(width: 900, height: 700), contentSize: CGSize(width: 3_400, height: 2_800))
        let zoom: CGFloat = 1.1
        var center = CGPoint(x: 1_200, y: 980)

        for _ in 0..<100 {
            let offset = CanvasWorkspaceMath.targetOffset(centering: center, zoom: zoom, in: metrics)
            center = CanvasWorkspaceMath.logicalCenter(of: metrics.scrolled(to: offset), zoom: zoom)
        }

        #expect(abs(center.x - 1_200) <= 1)
        #expect(abs(center.y - 980) <= 1)
    }
}
