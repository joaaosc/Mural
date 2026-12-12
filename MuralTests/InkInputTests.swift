import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// O arrasto que vira traço ou apaga: os limites do mural, a troca de ferramenta no meio do gesto e as distâncias convertidas
/// pelo zoom.
@Suite("Entrada do desenho")
@MainActor
struct InkInputTests {
    @Test("O traço não passa da folga que existe em qualquer zoom, à esquerda e acima, nem do teto do mural")
    func strokeStaysInsideTheBoard() {
        let minimum = -CanvasZoom.slack / CanvasZoom.range.upperBound
        #expect(InkInputLayer.minimumCoordinate == minimum)
        // A folga com o mural reduzido (40 %) é maior que a de 250 %: um ponto nela é trazido para a de 250 %.
        let state = InkCanvasState()
        state.extendStroke(from: CGPoint(x: -9_000, y: -5_000), to: CGPoint(x: -9_000, y: 2_000_000), zoom: 0.4)
        #expect(state.livePoints == [CGPoint(x: minimum, y: minimum), CGPoint(x: minimum, y: BoardLayout.maximumCoordinate)])
        #expect(InkInputLayer.clamped(CGPoint(x: 10, y: -20)) == CGPoint(x: 10, y: -20), "dentro da área, nada muda")
        #expect(InkInputLayer.clamped(CGPoint(x: 3e6, y: 0)) == CGPoint(x: InkInputLayer.maximumCoordinate, y: 0))
        #expect(InkInputLayer.maximumCoordinate == CGFloat(BoardLayout.maximumCoordinate))
    }

    @Test("Trocar de ferramenta no meio do arrasto ignora o resto dele até soltar; o arrasto seguinte desenha")
    func toolChangeMidDragIsIgnoredUntilRelease() {
        let state = InkCanvasState()
        state.extendStroke(from: .zero, to: CGPoint(x: 10, y: 0), zoom: 1)
        #expect(state.livePoints.count == 2)

        state.invalidateGesture()
        #expect(state.livePoints.isEmpty, "o traço pela metade sai")
        #expect(state.isGestureInvalidated)
        state.extendStroke(from: .zero, to: CGPoint(x: 40, y: 0), zoom: 1)
        #expect(state.livePoints.isEmpty, "o resto do arrasto não vira um traço que começa no meio do caminho")

        state.endGesture()
        #expect(!state.isGestureInvalidated)
        state.extendStroke(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 110, y: 100), zoom: 1)
        #expect(state.livePoints == [CGPoint(x: 100, y: 100), CGPoint(x: 110, y: 100)], "o arrasto seguinte vale")
    }

    @Test("A 250 % o traço guarda pontos mais próximos no mural, e a 40 % mais distantes: 1,5 pt na tela nos dois")
    func pointSpacingFollowsTheZoom() {
        #expect(abs(InkInputLayer.spacing(zoom: 2.5) - 0.6) < 1e-9)
        #expect(abs(InkInputLayer.spacing(zoom: 0.4) - 3.75) < 1e-9)

        let zoomedIn = InkCanvasState()
        zoomedIn.extendStroke(from: .zero, to: CGPoint(x: 1, y: 0), zoom: 2.5)
        zoomedIn.extendStroke(from: .zero, to: CGPoint(x: 1.7, y: 0), zoom: 2.5)
        #expect(zoomedIn.livePoints.count == 3, "0,7 pt do mural são 1,75 pt na tela a 250 %: o ponto entra")

        let zoomedOut = InkCanvasState()
        zoomedOut.extendStroke(from: .zero, to: CGPoint(x: 1, y: 0), zoom: 0.4)
        zoomedOut.extendStroke(from: .zero, to: CGPoint(x: 4, y: 0), zoom: 0.4)
        #expect(zoomedOut.livePoints.count == 2, "3 pt do mural são 1,2 pt na tela a 40 %: tremor, não entra")
        zoomedOut.extendStroke(from: .zero, to: CGPoint(x: 5, y: 0), zoom: 0.4)
        #expect(zoomedOut.livePoints.count == 3)
    }

    @Test("O alcance do apagador é o mesmo na tela em qualquer zoom: maior no mural reduzido, menor no ampliado")
    func eraserReachFollowsTheZoom() {
        let line = InkStroke(
            points: [BoardPoint(x: 0, y: 0), BoardPoint(x: 200, y: 0)], width: 2, color: .black, tool: .pen
        ).normalized()
        // 10 pt na tela: 4 pt do mural a 250 %, 25 pt a 40 %.
        #expect(abs(InkInputLayer.eraserRadius(reach: 10, zoom: 2.5) - 4) < 1e-9)
        #expect(abs(InkInputLayer.eraserRadius(reach: 10, zoom: 0.4) - 25) < 1e-9)
        let passing = (from: CGPoint(x: 50, y: 20), to: CGPoint(x: 150, y: 20))
        let near = InkInputLayer.strokesTouched(
            from: passing.from, to: passing.to, radius: InkInputLayer.eraserRadius(reach: 10, zoom: 0.4), among: [line])
        #expect(near == [line.id], "20 pt do mural a 40 % são 8 pt na tela: encosta")
        let far = InkInputLayer.strokesTouched(
            from: passing.from, to: passing.to, radius: InkInputLayer.eraserRadius(reach: 10, zoom: 2.5), among: [line])
        #expect(far.isEmpty, "20 pt do mural a 250 % são 50 pt na tela: não encosta")
    }

    @Test("Um arrasto rápido não pula um traço fino entre dois eventos do ponteiro")
    func fastEraserDragDoesNotSkipAStroke() {
        let thin = InkStroke(
            points: [BoardPoint(x: 100, y: -50), BoardPoint(x: 100, y: 50)], width: 1, color: .black, tool: .pen
        ).normalized()
        let touched = InkInputLayer.strokesTouched(
            from: CGPoint(x: 0, y: 0), to: CGPoint(x: 400, y: 0), radius: 4, among: [thin])
        #expect(touched == [thin.id])
        #expect(InkInputLayer.strokesTouched(from: .zero, to: .zero, radius: .nan, among: [thin]).isEmpty)
    }
}
