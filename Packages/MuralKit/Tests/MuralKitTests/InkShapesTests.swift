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
        #expect(InkShapes.curve(from: point(5, 5), through: point(5.2, 5), point(5.3, 5), to: point(5.5, 5)).isEmpty)
        #expect(InkShapes.Draft(.curve, from: point(5, 5), to: point(6, 5)).points(arrowHeadLength: 10).isEmpty)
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
        #expect(InkShapes.curve(from: point(0, 0), through: nan, point(30, 0), to: point(50, 0)).isEmpty)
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

    // MARK: Curva continuada (Return)

    /// A área onde um traço pode ficar, com folga: nenhum teste aqui encosta nela.
    private static let limits = BoardRect(x: -2_000, y: -2_000, width: 1_002_000, height: 1_002_000)

    private func continued(
        _ draft: InkShapes.Draft, minimum: Double = 40, visible: BoardRect? = nil, limits: BoardRect = Self.limits
    ) throws -> InkShapes.Draft {
        try #require(draft.continued(minimumLength: minimum, visible: visible, limits: limits))
    }

    /// Uma curva de 300 pt curvada pelas duas alças, em S.
    private var bent: InkShapes.Draft {
        InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
            .moving(.firstThrough, to: point(100, -80), constrained: false)
            .moving(.secondThrough, to: point(220, 40), constrained: false)
    }

    @Test("O trecho novo começa na ponta, sai na direção em que a curva chega a ela, reto e do tamanho da corda")
    func continuedPieceStartsAtTheEndAlongTheTangent() throws {
        let next = try continued(bent)
        #expect(next.pieceCount == 2)
        #expect(next.junction(1) == bent.end, "começa exatamente na ponta de antes")
        // A tangente do fim é a direção do segundo ponto de controle até a ponta.
        let (_, control2) = InkShapes.cubicControls(from: point(0, 0), through: point(100, -80), point(220, 40), to: point(300, 0))
        let tangent = point(bent.end.x - control2.x, bent.end.y - control2.y)
        let chord = point(next.end.x - bent.end.x, next.end.y - bent.end.y)
        #expect(abs(tangent.x * chord.y - tangent.y * chord.x) < 1e-9 * hypot(tangent.x, tangent.y) * hypot(chord.x, chord.y))
        #expect(tangent.x * chord.x + tangent.y * chord.y > 0, "para a frente, não para trás")
        #expect(abs(hypot(chord.x, chord.y) - 300) < 1e-9, "com o comprimento da corda do último trecho")
        // Reto, com as alças a ⅓ e a ⅔ e nenhuma presa.
        #expect(next.pieces[1].touched == (false, false))
        let first = try #require(next.point(of: .through(piece: 1, second: false)))
        let second = try #require(next.point(of: .through(piece: 1, second: true)))
        #expect(distance(first, InkShapes.lerp(bent.end, next.end, 1.0 / 3)) < 1e-9)
        #expect(distance(second, InkShapes.lerp(bent.end, next.end, 2.0 / 3)) < 1e-9)
        // O traço: o trecho de antes sai igual, a junção não se repete e o trecho novo fica na reta.
        let one = bent.points(arrowHeadLength: 10)
        let two = next.points(arrowHeadLength: 10)
        #expect(Array(two.prefix(one.count)) == one, "continuar não muda o que já estava desenhado")
        #expect(two[one.count] != bent.end, "a junção é um ponto só")
        #expect(two.last == next.end)
        let onLine = two.dropFirst(one.count).allSatisfy { p in
            abs(chord.x * (p.y - bent.end.y) - chord.y * (p.x - bent.end.x)) / 300 < 1e-6
        }
        #expect(onLine)
    }

    @Test("Sem tangente no fim, o trecho novo segue a corda do último trecho; sem corda, vai para a direita")
    func continuedFallsBackToTheChordAndThenToTheRight() throws {
        // Alças que põem o segundo ponto de controle em cima da ponta: a curva chega a ela sem direção.
        let cusp = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
            .moving(.firstThrough, to: point(100, 60), constrained: false)
            .moving(.secondThrough, to: point(700.0 / 3, 30), constrained: false)
        let alongTheChord = try continued(cusp)
        #expect(alongTheChord.end == point(600, 0))
        // Um laço que volta ao começo sem direção: nem tangente nem corda.
        let loop = InkShapes.Draft(.curve, from: point(50, 50), to: point(50, 50))
            .moving(.firstThrough, to: point(80, 20), constrained: false)
            .moving(.secondThrough, to: point(65, 35), constrained: false)
        let rightward = try continued(loop)
        #expect(rightward.end == point(90, 50), "para a direita, com o comprimento mínimo")
    }

    @Test("A ponta nova nasce na área visível: o trecho encurta até a borda e, sem lugar para o mínimo, gira até caber")
    func continuedStaysInsideTheVisibleArea() throws {
        let straight = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
        let shortened = try continued(straight, visible: BoardRect(x: -100, y: -200, width: 500, height: 400))
        #expect(shortened.end == point(400, 0), "encurta até a borda da direita")
        // A ponta a 10 pt da borda, de frente para ela: em vez de um trecho de 10 pt, ele vira 90° e anda rente à borda.
        let edge = BoardRect(x: -100, y: -200, width: 410, height: 400)
        let turned = try continued(straight, visible: edge)
        #expect(turned.end == point(300, 200))
        #expect(distance(straight.end, turned.end) >= 40)
        // Com a ponta fora da vista (o mural rolou), o trecho segue a direção sem o recorte.
        let elsewhere = try continued(straight, visible: BoardRect(x: 1_000, y: 1_000, width: 100, height: 100))
        #expect(elsewhere.end == point(600, 0))
        // E nunca passa da área onde um traço pode ficar.
        let limited = try continued(straight, limits: BoardRect(x: -10, y: -10, width: 360, height: 20))
        #expect(limited.end == point(350, 0))
        // Sem lugar nem para um trecho do tamanho mínimo de uma forma, não continua.
        #expect(straight.continued(minimumLength: 40, visible: nil, limits: BoardRect(x: -10, y: -1, width: 311, height: 1)) == nil)
    }

    @Test("Com a ponta a 10 pt da borda, na faixa da margem, ela ainda está à vista: a ponta nova entra na área reduzida")
    func continuedFromTheMarginStripFitsTheReducedArea() throws {
        let straight = InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0))
        let seen = BoardRect(x: -100, y: -200, width: 410, height: 400)
        let reduced = BoardRect(x: -76, y: -176, width: 362, height: 352)
        let next = try #require(
            straight.continued(minimumLength: 40, visible: seen, fitting: reduced, limits: Self.limits))
        #expect(next.end.x >= reduced.minX && next.end.x <= reduced.maxX)
        #expect(next.end.y >= reduced.minY && next.end.y <= reduced.maxY)
        #expect(distance(straight.end, next.end) >= InkShapes.minimumExtent)
    }

    @Test("Mover uma junção leva os dois trechos juntos: as alças presas seguem, as soltas ficam sobre a curva")
    func movingAJointKeepsThePiecesTogether() throws {
        let two = try continued(bent).moving(.through(piece: 1, second: false), to: point(400, -60), constrained: false)
        let joint = point(320, 90)
        let moved = two.moving(.joint(piece: 1), to: joint, constrained: false)
        #expect(moved.junction(1) == joint)
        #expect(moved.start == two.start && moved.end == two.end, "as pontas da curva ficam")
        let points = moved.points(arrowHeadLength: 10)
        #expect(points.filter { $0 == joint }.count == 1, "os trechos continuam colados, num ponto só")
        // Cada trecho como uma ponta movida: as alças presas vão pela semelhança da corda dele.
        let first = InkShapes.similarity(from: (two.junction(0), two.junction(1)), to: (two.junction(0), joint))
        #expect(distance(moved.pieces[0].through.0, first(two.pieces[0].through.0)) < 1e-9)
        #expect(distance(moved.pieces[0].through.1, first(two.pieces[0].through.1)) < 1e-9)
        let second = InkShapes.similarity(from: (two.junction(1), two.junction(2)), to: (joint, two.junction(2)))
        #expect(distance(moved.pieces[1].through.0, second(two.pieces[1].through.0)) < 1e-9)
        // A alça solta do trecho novo acompanha a curva.
        #expect(moved.pieces[1].touched == (true, false))
        #expect(points.contains { distance($0, moved.pieces[1].through.1) < 1e-9 })
    }

    @Test("Puxar uma alça do trecho novo só curva ele: o trecho de antes fica como estava")
    func handleOfTheNewPieceBendsOnlyIt() throws {
        let two = try continued(bent)
        let pulled = two.moving(.through(piece: 1, second: true), to: point(500, 70), constrained: false)
        #expect(pulled.point(of: .through(piece: 1, second: true)) == point(500, 70))
        #expect(pulled.pieces[0] == two.pieces[0])
        let drawn = bent.points(arrowHeadLength: 10).count
        #expect(Array(pulled.points(arrowHeadLength: 10).prefix(drawn)) == Array(two.points(arrowHeadLength: 10).prefix(drawn)))
        // Com Shift, o arco simétrico também fica no trecho da alça.
        let arch = two.moving(.through(piece: 1, second: false), to: point(450, -50), constrained: true)
        #expect(arch.pieces[1].touched == (true, true))
        #expect(arch.pieces[0] == two.pieces[0])
    }

    @Test("Com Shift a junção e o fim andam em 45° a partir da junção anterior")
    func shiftSnapsJointsFromThePreviousJunction() throws {
        let two = try continued(InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0)))
        let joint = two.moving(.joint(piece: 1), to: point(310, 290), constrained: true).junction(1)
        #expect(abs(joint.x - joint.y) < 1e-9, "43° a partir do começo vira 45°")
        let end = two.moving(.end, to: point(620, 330), constrained: true).end
        #expect(abs((end.x - 300) - end.y) < 1e-9, "a partir da junção, que fica parada")
    }

    @Test("O toque prefere as alças da curva às pontas e o trecho novo ao antigo; as junções são alças de ponta")
    func touchPrefersTheNewestPiece() throws {
        let two = try continued(InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0)))
        #expect(
            two.handles.map(\.handle) == [
                .through(piece: 1, second: false), .through(piece: 1, second: true), .firstThrough, .secondThrough,
                .joint(piece: 1), .end, .start,
            ])
        #expect(!InkShapes.Draft.Handle.joint(piece: 1).isCurveHandle)
        #expect(InkShapes.Draft.Handle.through(piece: 1, second: false).isCurveHandle)
        #expect(two.handle(near: point(302, 4), within: 12) == .joint(piece: 1))
        // Na curva de um trecho a ordem é a de sempre.
        let one = InkShapes.Draft(.curve, from: point(0, 0), to: point(30, 0))
        #expect(one.handles.map(\.handle) == [.firstThrough, .secondThrough, .start, .end])
    }

    @Test("No teto de trechos a curva não continua mais")
    func continuationStopsAtThePieceCeiling() throws {
        var draft = InkShapes.Draft(.curve, from: point(0, 0), to: point(100, 0))
        for _ in 1..<InkShapes.maximumCurvePieces { draft = try continued(draft) }
        #expect(draft.pieceCount == InkShapes.maximumCurvePieces)
        #expect(draft.continued(minimumLength: 40, visible: nil, limits: Self.limits) == nil)
        #expect(
            InkShapes.Draft(.line, from: point(0, 0), to: point(100, 0)).continued(minimumLength: 40, visible: nil, limits: Self.limits)
                == nil, "só a curva continua")
    }

    @Test("Muitos trechos longos e curvados não passam do teto de pontos, e as alças de cada um continuam pontos guardados")
    func manyLongPiecesRespectThePointCeiling() throws {
        let far = BoardRect(x: -1e9, y: -1e9, width: 2e9, height: 2e9)
        var draft = InkShapes.Draft(.curve, from: point(0, 0), to: point(20_000, 0))
        for piece in 0..<InkShapes.maximumCurvePieces {
            if piece > 0 { draft = try continued(draft, limits: far) }
            // Cada trecho bem curvado: a alça de ⅓ longe da corda, para ele pedir o teto de amostras.
            let a = draft.junction(piece)
            let b = draft.junction(piece + 1)
            let bend = point(a.x + (b.x - a.x) / 3 - (b.y - a.y) * 0.7, a.y + (b.y - a.y) / 3 + (b.x - a.x) * 0.7)
            draft = draft.moving(.through(piece: piece, second: false), to: bend, constrained: false)
        }
        let points = draft.points(arrowHeadLength: 10)
        #expect(points.count <= InkStroke.maximumPoints)
        #expect(points.count > InkStroke.maximumPoints - 3 * InkShapes.maximumCurvePieces - 32, "o teto é quase todo usado")
        for piece in 0..<draft.pieceCount {
            for second in [false, true] {
                let handle = try #require(draft.point(of: .through(piece: piece, second: second)))
                #expect(points.contains { distance($0, handle) < 1e-6 }, "alça \(second ? "⅔" : "⅓") do trecho \(piece)")
            }
        }
        let stroke = InkStroke(points: points, width: 2, color: .black, tool: .pen)
        #expect(stroke.normalized().points.count == points.count, "a normalização não precisa reduzir")
    }

    @Test("Um trecho encolhido não apaga a curva; com todos encolhidos, é um clique; valores não finitos não mudam nada")
    func degenerateContinuedCurves() throws {
        let two = try continued(InkShapes.Draft(.curve, from: point(0, 0), to: point(300, 0)))
        let collapsed = two.moving(.end, to: two.junction(1), constrained: false)
        #expect(collapsed.points(arrowHeadLength: 10).first == point(0, 0), "o primeiro trecho continua lá")
        let dot = two.moving(.joint(piece: 1), to: point(0, 0), constrained: false).moving(.end, to: point(0, 0), constrained: false)
        #expect(dot.points(arrowHeadLength: 10).isEmpty)
        #expect(two.moving(.joint(piece: 1), to: point(.nan, 0), constrained: false) == two)
        #expect(two.moving(.through(piece: 1, second: false), to: point(0, .infinity), constrained: false) == two)
        #expect(two.moving(.joint(piece: 2), to: point(5, 5), constrained: false) == two, "uma junção que a curva não tem")
        #expect(two.moving(.through(piece: 4, second: true), to: point(5, 5), constrained: false) == two)
        #expect(bent.continued(minimumLength: .nan, visible: nil, limits: Self.limits) == nil)
        #expect(bent.continued(minimumLength: 40, visible: nil, limits: BoardRect(x: .nan, y: 0, width: 10, height: 10)) == nil)
        let ignored = try continued(bent, visible: BoardRect(x: .infinity, y: 0, width: 10, height: 10))
        let plain = try continued(bent)
        #expect(ignored == plain, "uma área visível inválida não vale")
    }
}
