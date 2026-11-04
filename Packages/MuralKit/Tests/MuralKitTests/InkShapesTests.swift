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

    // MARK: Curva pelas alças

    /// A distância com sinal até a reta da corda de `start` a `end`: positiva de um lado, negativa do outro.
    private func signedHeight(_ p: BoardPoint, from start: BoardPoint, to end: BoardPoint) -> Double {
        let length = distance(start, end)
        return ((end.x - start.x) * (p.y - start.y) - (end.y - start.y) * (p.x - start.x)) / length
    }

    /// Os pontos da curva da forma, com a contagem de trechos (múltipla de 3).
    private func curvePoints(_ draft: InkShapes.Draft) throws -> (points: [BoardPoint], segments: Int) {
        let points = draft.points(arrowHeadLength: 10)
        try #require(points.count > 1)
        return (points, points.count - 1)
    }

    @Test("A curva passa pelas duas alças, a ⅓ e a ⅔ do caminho, que são pontos guardados")
    func curvePassesThroughBothHandles() throws {
        let start = point(0, 0)
        let end = point(300, 0)
        let first = point(80, -90)
        let second = point(230, 60)
        let points = InkShapes.curve(from: start, through: first, second, to: end)
        let segments = points.count - 1
        #expect(segments.isMultiple(of: 3))
        #expect(points.first == start)
        #expect(points.last == end)
        #expect(distance(points[segments / 3], first) < 1e-9)
        #expect(distance(points[2 * segments / 3], second) < 1e-9)
        #expect(largestGap(points) <= InkShapes.defaultSpacing + 1e-9)
    }

    @Test("Alças a menos de meio ponto da corda dão a reta, com as alças a ⅓ e a ⅔ dela")
    func handlesOnTheChordMakeALine() {
        let start = point(10, 20)
        let end = point(310, 20)
        let points = InkShapes.curve(from: start, through: point(120, 20.4), point(200, 19.7), to: end)
        #expect(points.allSatisfy { abs($0.y - 20) < 1e-9 }, "reta")
        let segments = points.count - 1
        #expect(distance(points[segments / 3], point(110, 20)) < 1e-9)
        #expect(distance(points[2 * segments / 3], point(210, 20)) < 1e-9)
    }

    @Test("A curva recém-desenhada é a reta, com as alças sobre ela e nenhuma presa")
    func newCurveIsStraight() throws {
        let draft = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 150))
        let through = try #require(draft.through)
        #expect(distance(through.0, point(100, 50)) < 1e-9)
        #expect(distance(through.1, point(200, 100)) < 1e-9)
        #expect(draft.touched == (false, false))
        let (points, _) = try curvePoints(draft)
        #expect(points.allSatisfy { abs(signedHeight($0, from: point(0, 0), to: point(300, 150))) < 1e-9 })
    }

    @Test(
        "Puxar uma alça só faz um arco, sem trocar de lado, com o ápice na alça puxada",
        arguments: [
            (InkShapes.Draft.Handle.firstThrough, 100.0, -60.0), (.firstThrough, 150.0, 90.0), (.firstThrough, 60.0, -15.0),
            (.secondThrough, 200.0, -60.0), (.secondThrough, 260.0, 120.0),
        ])
    func oneHandleMakesAnArch(handle: InkShapes.Draft.Handle, x: Double, y: Double) throws {
        let start = point(0, 0)
        let end = point(300, 0)
        let pulled = point(x, y)
        let draft = InkShapes.Draft(.curve, from: start, to: end).moving(handle, to: pulled, constrained: false)
        #expect(draft.point(of: handle) == pulled)
        let (points, _) = try curvePoints(draft)
        let heights = points.map { signedHeight($0, from: start, to: end) }
        // Todo ponto do mesmo lado da alça (ou sobre a corda): um arco, não um S.
        #expect(heights.allSatisfy { $0 * y >= -1e-9 })
        // O ápice é a alça: nenhum ponto vai mais longe da corda do que ela.
        #expect((heights.map(abs).max() ?? 0) <= abs(y) + 1e-9)
        // A outra alça, solta, acompanha a curva: está sobre ela.
        let other = try #require(draft.point(of: handle == .firstThrough ? .secondThrough : .firstThrough))
        #expect(points.contains { distance($0, other) < 1e-9 })
    }

    @Test("Puxar as duas alças para lados opostos faz um S")
    func twoOppositeHandlesMakeAnS() throws {
        let start = point(0, 0)
        let end = point(300, 0)
        let draft = InkShapes.Draft(.curve, from: start, to: end)
            .moving(.firstThrough, to: point(100, -70), constrained: false)
            .moving(.secondThrough, to: point(200, 70), constrained: false)
        #expect(draft.touched == (true, true))
        let heights = try curvePoints(draft).points.map { signedHeight($0, from: start, to: end) }
        #expect(heights.contains { $0 < -10 })
        #expect(heights.contains { $0 > 10 })
    }

    @Test("A alça já puxada fica presa quando a outra é puxada, e pegar a alça solta não muda a curva")
    func pinnedHandleStaysAndGrabbingTheFreeOneDoesNotJump() throws {
        let pulled = point(110, -80)
        let bent = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
            .moving(.firstThrough, to: pulled, constrained: false)
        let free = try #require(bent.point(of: .secondThrough))
        // Pegar a alça solta e soltá-la onde estava: as duas ficam presas e o desenho não muda.
        let grabbed = bent.moving(.secondThrough, to: free, constrained: false)
        #expect(grabbed.touched == (true, true))
        let before = try curvePoints(bent).points
        let after = try curvePoints(grabbed).points
        #expect(before.count == after.count)
        #expect(zip(before, after).allSatisfy { distance($0, $1) < 1e-6 })
        // Puxar a segunda não mexe na primeira.
        let moved = grabbed.moving(.secondThrough, to: point(220, 90), constrained: false)
        #expect(moved.point(of: .firstThrough) == pulled)
    }

    @Test("Puxar uma alça a partir da reta não faz a outra pular")
    func freeHandleStartsWhereItWas() throws {
        let draft = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
        let nudged = draft.moving(.firstThrough, to: point(100, -0.01), constrained: false)
        let free = try #require(nudged.point(of: .secondThrough))
        #expect(distance(free, point(200, 0)) < 0.01)
    }

    @Test("Com Shift a alça da curva faz um arco simétrico, com as duas presas")
    func shiftMakesASymmetricArch() throws {
        let start = point(0, 0)
        let end = point(300, 0)
        let draft = InkShapes.Draft(.curve, from: start, to: end)
            .moving(.firstThrough, to: point(140, -90), constrained: true)
        let through = try #require(draft.through)
        #expect(draft.touched == (true, true))
        #expect(distance(through.0, point(100, -90)) < 1e-9)
        #expect(distance(through.1, point(200, -90)) < 1e-9)
        let (points, segments) = try curvePoints(draft)
        // Simétrico em volta do meio da corda: cada ponto tem o espelho do outro lado.
        for index in 0...segments {
            let mirrored = point(300 - points[index].x, points[index].y)
            #expect(distance(mirrored, points[segments - index]) < 1e-6)
        }
    }

    @Test("Mover uma ponta da curva gira e estica a curva sem mudar o desenho")
    func movingAnEndKeepsTheShape() throws {
        let bent = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
            .moving(.firstThrough, to: point(90, -70), constrained: false)
            .moving(.secondThrough, to: point(220, 40), constrained: false)
        // A ponta vai de (300, 0) para (0, 600): a corda gira 90° e dobra.
        let moved = bent.moving(.end, to: point(0, 600), constrained: false)
        let through = try #require(moved.through)
        // Girar (x, y) em 90° é (−y, x); dobrar é ×2.
        #expect(distance(through.0, point(140, 180)) < 1e-9)
        #expect(distance(through.1, point(-80, 440)) < 1e-9)
        #expect(moved.touched == (true, true))
    }

    @Test("Com Shift a ponta da curva põe a corda em 45°, e a alça solta continua sobre a curva")
    func shiftSnapsTheChord() throws {
        let bent = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
            .moving(.firstThrough, to: point(100, -60), constrained: false)
        let moved = bent.moving(.end, to: point(290, 270), constrained: true)
        #expect(abs(moved.end.x - moved.end.y) < 1e-9, "a corda fica a 45°")
        let free = try #require(moved.point(of: .secondThrough))
        #expect(try curvePoints(moved).points.contains { distance($0, free) < 1e-9 })
        // Desenhar com Shift também põe a corda em 45°.
        let drawn = InkShapes.Draft(.curve, from: point(0, 0), to: point(100, 92), constrained: true)
        #expect(abs(drawn.end.x - drawn.end.y) < 1e-9)
    }

    // MARK: Pontas e cantos

    @Test("O canto arrastado do retângulo anda e o oposto fica; com Shift, quadrado a partir do oposto")
    func rectangleCornersMove() {
        let draft = InkShapes.Draft(.rectangle, from: point(0, 0), to: point(100, 50))
        let moved = draft.moving(.startXEndY, to: point(-20, 80), constrained: false)
        #expect(moved.start == point(-20, 0))
        #expect(moved.end == point(100, 80))
        // O canto oposto ao arrastado, (100, 0), não se mexe; com Shift o lado maior vale para os dois.
        let square = draft.moving(.startXEndY, to: point(-20, 60), constrained: true)
        #expect(square.start == point(-20, 0))
        #expect(square.end == point(100, 120))
        let corner = draft.moving(.end, to: point(140, 70), constrained: true)
        #expect(corner.start == point(0, 0))
        #expect(corner.end == point(140, 140))
        // Uma alça que o retângulo não tem não muda nada.
        #expect(draft.moving(.firstThrough, to: point(5, 5), constrained: false) == draft)
        #expect(draft.handles.map(\.handle) == [.start, .endXStartY, .end, .startXEndY])
    }

    @Test("A ponta da linha e da seta anda; com Shift, em 45° a partir da outra ponta")
    func lineEndsSnap() {
        let line = InkShapes.Draft(.line, from: point(0, 0), to: point(100, 0))
        let free = line.moving(.end, to: point(100, 37), constrained: false)
        #expect(free.end == point(100, 37))
        let snapped = line.moving(.end, to: point(100, 37), constrained: true)
        #expect(abs(snapped.end.y) < 1e-9, "20° vira horizontal")
        let arrow = InkShapes.Draft(.arrow, from: point(0, 0), to: point(100, 0))
        let start = arrow.moving(.start, to: point(10, 85), constrained: true)
        #expect(abs((100 - start.start.x) - start.start.y) < 1e-9, "a partir da ponta que ficou, 45°")
    }

    @Test("O toque pega a alça mais perto dentro do raio; longe de todas, nenhuma")
    func touchFindsTheNearestHandle() {
        let draft = InkShapes.Draft(.curve, from: point(0, 0), to: point(30, 0))
        // As alças da curva ficam a 10 e 20; a ponta a 30.
        #expect(draft.handle(near: point(12, 3), within: 6) == .firstThrough)
        #expect(draft.handle(near: point(27, 0), within: 6) == .end)
        #expect(draft.handle(near: point(15, 40), within: 6) == nil)
        #expect(draft.handle(near: point(.nan, 0), within: 6) == nil)
    }

    // MARK: Casos degenerados

    @Test("Pontas juntas: só um laço do tamanho mínimo vira curva; valores não finitos não viram nada")
    func degenerateCurves() {
        let a = point(50, 50)
        #expect(InkShapes.curve(from: a, through: a, a, to: a).isEmpty, "um clique")
        let loop = InkShapes.curve(from: a, through: point(80, 20), point(80, 80), to: a)
        #expect(!loop.isEmpty, "o laço tem tamanho")
        #expect(loop.allSatisfy { $0.x.isFinite && $0.y.isFinite })
        #expect(InkShapes.curve(from: a, through: point(.nan, 0), a, to: point(90, 50)).isEmpty)
        #expect(InkShapes.curve(from: a, through: a, a, to: point(.infinity, 50)).isEmpty)
        // A ponta levada até a outra e de volta não estoura: tudo continua finito.
        let bent = InkShapes.Draft(.curve, from: point(0, 0), to: point(100, 0))
            .moving(.firstThrough, to: point(30, -40), constrained: false)
        let collapsed = bent.moving(.end, to: point(0, 0), constrained: false)
        let reopened = collapsed.moving(.end, to: point(200, 50), constrained: false)
        for draft in [collapsed, reopened] {
            let handles = draft.handles.map(\.point)
            #expect(handles.allSatisfy { $0.x.isFinite && $0.y.isFinite })
            #expect(draft.points(arrowHeadLength: 10).allSatisfy { $0.x.isFinite && $0.y.isFinite })
        }
        #expect(bent.moving(.end, to: point(.nan, 3), constrained: false) == bent)
    }

    @Test("Uma curva enorme para no teto de pontos e continua com as alças em pontos guardados")
    func hugeCurveRespectsTheCeiling() {
        let first = point(300_000, -400_000)
        let second = point(700_000, 400_000)
        let points = InkShapes.curve(from: point(0, 0), through: first, second, to: point(1_000_000, 0))
        let segments = points.count - 1
        #expect(points.count <= InkStroke.maximumPoints)
        #expect(segments.isMultiple(of: 3))
        #expect(distance(points[segments / 3], first) < 1e-6)
        #expect(distance(points[2 * segments / 3], second) < 1e-6)
    }
}
