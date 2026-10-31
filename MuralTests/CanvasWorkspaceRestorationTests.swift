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
        let viewport = CGSize(width: 800, height: 600)
        let zoom: CGFloat = 1.25
        let content = CGSize(width: 2_800, height: 2_200)
        let offset = CanvasWorkspaceMath.targetOffset(
            logicalCenter: center, zoom: zoom, viewport: viewport, contentSize: content)
        let restored = CanvasWorkspaceMath.logicalCenter(contentOffset: offset, viewport: viewport, zoom: zoom)

        #expect(abs(restored.x - center.x) <= 1)
        #expect(abs(restored.y - center.y) <= 1)
    }

    @Test("Resize usa centro lógico e limita ao alcance real")
    func resizeClampsToReachableContent() {
        let offset = CanvasWorkspaceMath.targetOffset(
            logicalCenter: CGPoint(x: 10_000, y: 10_000),
            zoom: 1,
            viewport: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 1_200, height: 900)
        )

        #expect(offset == CGPoint(x: 300, y: 200))
    }

    @Test("A posição só é restaurada com a folga do mural já no layout")
    func restorationWaitsForCanvasPadding() {
        let viewport = CGSize(width: 1_000, height: 800)
        // Primeiro passe: o layout ainda não conhecia a janela, e a rolagem só alcançaria (0, 110).
        let firstPass = CanvasScrollMetrics(contentOffset: .zero, containerSize: viewport, contentSize: CGSize(width: 700, height: 910))
        #expect(!firstPass.includesCanvasPadding)

        // Mural pequeno: uma janela de folga antes, o conteúdo com a folga depois (duas janelas no mínimo).
        let settled = CanvasScrollMetrics(contentOffset: .zero, containerSize: viewport, contentSize: CGSize(width: 3_000, height: 2_400))
        #expect(settled.includesCanvasPadding)
    }

    @Test("Insets entram no centro lógico e no intervalo alcançável")
    func insetsRoundTrip() {
        let insets = EdgeInsets(top: 20, leading: 24, bottom: 32, trailing: 40)
        let center = CGPoint(x: 1_200, y: 980)
        let viewport = CGSize(width: 900, height: 700)
        let content = CGSize(width: 3_400, height: 2_800)
        let offset = CanvasWorkspaceMath.targetOffset(
            logicalCenter: center,
            zoom: 1.1,
            viewport: viewport,
            contentSize: content,
            contentInsets: insets)
        let restored = CanvasWorkspaceMath.logicalCenter(
            contentOffset: offset,
            viewport: viewport,
            zoom: 1.1,
            contentInsets: insets)

        #expect(abs(restored.x - center.x) <= 1)
        #expect(abs(restored.y - center.y) <= 1)
    }

    @Test("VisibleRect preserva o centro com offset negativo e insets assimétricos")
    func visibleRectUsesDocumentedGeometry() {
        let metrics = CanvasScrollMetrics(
            contentOffset: CGPoint(x: -24, y: -20),
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 3_400, height: 2_800),
            contentInsets: EdgeInsets(top: 20, leading: 24, bottom: 32, trailing: 40),
            visibleRect: CGRect(x: -24, y: -20, width: 900, height: 700))
        let center = CanvasWorkspaceMath.logicalCenter(visibleRect: metrics.visibleRect, zoom: 1.25)

        #expect(center == CGPoint(x: 340.8, y: 264))
        #expect(
            CanvasWorkspaceMath.targetOffset(
                logicalCenter: CGPoint(x: -100, y: -100),
                zoom: 1,
                viewport: metrics.containerSize,
                contentSize: metrics.contentSize,
                contentInsets: metrics.contentInsets)
                == CGPoint(x: -24, y: -20))
        #expect(
            CanvasWorkspaceMath.targetOffset(
                logicalCenter: CGPoint(x: 10_000, y: 10_000),
                zoom: 1,
                viewport: metrics.containerSize,
                contentSize: metrics.contentSize,
                contentInsets: metrics.contentInsets)
                == CGPoint(x: 2_540, y: 2_132))
    }

    @Test("Ponto de drop respeita rolagem e zoom")
    func dropPointUsesVisibleOriginAndZoom() {
        let point = CanvasWorkspaceMath.logicalPoint(
            localPoint: CGPoint(x: 300, y: 180),
            visibleRect: CGRect(x: 900, y: 420, width: 800, height: 600),
            zoom: 1.5)

        #expect(point == CGPoint(x: 800, y: 400))
    }

    @Test("Cem ciclos não acumulam drift")
    func repeatedCaptureRestoreDoesNotDrift() {
        let viewport = CGSize(width: 900, height: 700)
        let content = CGSize(width: 3_400, height: 2_800)
        let zoom: CGFloat = 1.1
        var center = CGPoint(x: 1_200, y: 980)

        for _ in 0..<100 {
            let offset = CanvasWorkspaceMath.targetOffset(
                logicalCenter: center, zoom: zoom, viewport: viewport, contentSize: content)
            center = CanvasWorkspaceMath.logicalCenter(
                contentOffset: offset, viewport: viewport, zoom: zoom)
        }

        #expect(abs(center.x - 1_200) <= 1)
        #expect(abs(center.y - 980) <= 1)
    }
}
