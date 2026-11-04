import Foundation
import Testing

@testable import MuralKit

@Suite("Formas do menu Desenhar")
struct InkShapesTests {
    private func point(_ x: Double, _ y: Double) -> BoardPoint {
        BoardPoint(x: x, y: y)
    }

    private func distance(_ a: BoardPoint, _ b: BoardPoint) -> Double {
        hypot(b.x - a.x, b.y - a.y)
    }

    /// Maior distância entre pontos vizinhos da lista.
    private func largestGap(_ points: [BoardPoint]) -> Double {
        zip(points, points.dropFirst()).map { distance($0, $1) }.max() ?? 0
    }

    // MARK: Linha e seta

    @Test("A linha é só as duas pontas: a suavização não mexe em traço com dois pontos")
    func lineIsJustTheEnds() {
        #expect(InkShapes.line(from: point(10, 10), to: point(110, 60)) == [point(10, 10), point(110, 60)])
    }

    @Test("Um clique sem arrasto não vira forma")
    func clickMakesNothing() {
        #expect(InkShapes.line(from: point(5, 5), to: point(6, 5)).isEmpty)
        #expect(InkShapes.arrow(from: point(5, 5), to: point(5, 6), headLength: 10).isEmpty)
        #expect(InkShapes.rectangle(from: point(5, 5), to: point(6, 6)).isEmpty)
        #expect(InkShapes.ellipse(from: point(5, 5), to: point(6, 6)).isEmpty)
        #expect(InkShapes.quadraticCurve(from: point(5, 5), control: point(5, 5), to: point(5.5, 5)).isEmpty)
    }

    @Test("A seta é um traço só: chega à ponta, vai a uma aba, volta à ponta e vai à outra")
    func arrowVisitsTheTipTwice() {
        let tip = point(100, 0)
        let points = InkShapes.arrow(from: point(0, 0), to: tip, headLength: 12)
        #expect(points.first == point(0, 0))
        // A ponta é vértice duas vezes: ao chegar pela haste e ao voltar da primeira aba.
        #expect(points.filter { distance($0, tip) < 1e-9 }.count == 2)
        // As abas ficam simétricas em volta da haste, atrás da ponta; fora da linha da haste (o ponto da haste a 12 pt da
        // ponta também está a essa distância).
        let wings = points.filter { abs(distance($0, tip) - 12) < 1e-6 && abs($0.y) > 1e-9 }
        #expect(wings.count == 2)
        #expect(wings.allSatisfy { $0.x < tip.x })
        #expect(abs(wings[0].y + wings[1].y) < 1e-6)
    }

    @Test("A ponta da seta nunca passa de metade da haste")
    func shortArrowKeepsItsShaft() {
        let points = InkShapes.arrow(from: point(0, 0), to: point(10, 0), headLength: 40)
        let reach = points.map { distance($0, point(10, 0)) }.max() ?? 0
        #expect(reach <= 10 + 1e-9)
        #expect(points.allSatisfy { distance($0, point(10, 0)) <= 10 + 1e-9 })
    }

    // MARK: Retângulo e elipse

    @Test("O retângulo é fechado, tem os quatro cantos e todo ponto na borda, em qualquer direção do arrasto")
    func rectangleIsClosedOnTheBorder() {
        let points = InkShapes.rectangle(from: point(80, 50), to: point(20, 10))
        #expect(points.first == points.last)
        for corner in [point(20, 10), point(80, 10), point(80, 50), point(20, 50)] {
            #expect(points.contains(corner), "canto \(corner)")
        }
        let onBorder = points.allSatisfy { p in
            (abs(p.x - 20) < 1e-9 || abs(p.x - 80) < 1e-9) || (abs(p.y - 10) < 1e-9 || abs(p.y - 50) < 1e-9)
        }
        #expect(onBorder)
        #expect(points.count <= 13, "quatro quinas com dois alfinetes cada, mais o fechamento: o arquivo fica pequeno")
    }

    @Test("Depois da suavização do desenho, a quina do retângulo desvia menos de 1 pt da borda")
    func smoothingKeepsCornersSharp() {
        let points = InkShapes.rectangle(from: point(0, 0), to: point(200, 120))
        let smoothed = InkGeometry.smoothed(points)
        // Distância de cada ponto suavizado até a borda do retângulo.
        let distances = smoothed.map { p -> Double in
            let inside = p.x >= 0 && p.x <= 200 && p.y >= 0 && p.y <= 120
            let toBorder = min(abs(p.x), abs(p.x - 200), abs(p.y), abs(p.y - 120))
            return inside ? toBorder : max(-p.x, p.x - 200, -p.y, p.y - 120, 0)
        }
        #expect((distances.max() ?? 0) < 1)
    }

    @Test("A elipse é fechada, com todo ponto sobre ela e vizinhos próximos")
    func ellipseIsClosedAndOnTheCurve() {
        let points = InkShapes.ellipse(from: point(0, 0), to: point(200, 100))
        #expect(points.first == points.last)
        let onCurve = points.allSatisfy { p in
            let value = pow((p.x - 100) / 100, 2) + pow((p.y - 50) / 50, 2)
            return abs(value - 1) < 1e-9
        }
        #expect(onCurve)
        #expect(largestGap(points) <= InkShapes.defaultSpacing * 1.1)
    }

    // MARK: Curva

    @Test("A curva sai de uma ponta, chega na outra e passa pelo ponto da Bézier no meio")
    func quadraticCurveFollowsBezier() {
        let start = point(0, 0)
        let control = point(50, 100)
        let end = point(100, 0)
        let points = InkShapes.quadraticCurve(from: start, control: control, to: end)
        #expect(points.first == start)
        #expect(points.last == end)
        // B(0,5) = 0,25 início + 0,5 controle + 0,25 fim = (50, 50).
        #expect(points.contains { distance($0, point(50, 50)) < 1 })
        #expect(largestGap(points) <= InkShapes.defaultSpacing + 1e-9)
    }

    // MARK: Shift

    @Test(
        "Com Shift o retângulo vira quadrado em qualquer direção",
        arguments: [(30.0, 10.0), (-30.0, 10.0), (10.0, -30.0), (-10.0, -30.0)])
    func squaredCornerInEveryQuadrant(dx: Double, dy: Double) {
        let corner = InkShapes.squaredCorner(from: point(100, 100), to: point(100 + dx, 100 + dy))
        #expect(abs(abs(corner.x - 100) - 30) < 1e-9)
        #expect(abs(abs(corner.y - 100) - 30) < 1e-9)
        #expect((corner.x - 100).sign == dx.sign)
        #expect((corner.y - 100).sign == dy.sign)
    }

    @Test("Com Shift a linha para no múltiplo de 45° mais perto, com o mesmo comprimento")
    func snappedEndKeepsLength() {
        let start = point(0, 0)
        let end = InkShapes.snappedEnd(from: start, to: point(100, 30))
        #expect(abs(end.y) < 1e-9, "17° vira horizontal")
        #expect(abs(distance(start, end) - distance(start, point(100, 30))) < 1e-9)
        let diagonal = InkShapes.snappedEnd(from: start, to: point(100, 80))
        #expect(abs(diagonal.x - diagonal.y) < 1e-9, "39° vira 45°")
    }

    @Test("Valores não finitos não viram forma (e não travam a conta)")
    func nonFiniteInputsMakeNothing() {
        let nan = point(.nan, 5)
        #expect(InkShapes.line(from: nan, to: point(50, 5)).isEmpty)
        #expect(InkShapes.arrow(from: point(0, 0), to: point(50, .infinity), headLength: 10).isEmpty)
        #expect(InkShapes.rectangle(from: nan, to: point(50, 50)).isEmpty)
        #expect(InkShapes.ellipse(from: point(0, 0), to: point(.infinity, 50)).isEmpty)
        #expect(InkShapes.quadraticCurve(from: point(0, 0), control: nan, to: point(50, 0)).isEmpty)
    }

    // MARK: Tetos

    @Test("Uma forma enorme não passa do teto de pontos de um traço")
    func hugeShapeRespectsThePointCeiling() {
        let points = InkShapes.ellipse(from: point(0, 0), to: point(1_000_000, 1_000_000))
        #expect(points.count <= InkStroke.maximumPoints)
        #expect(points.first == points.last)
        let stroke = InkStroke(points: points, width: 2, color: .black, tool: .pen).normalized()
        #expect(stroke.points.count == points.count, "a normalização não precisa reduzir")
    }
}
