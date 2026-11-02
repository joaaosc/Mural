import Foundation
import Testing

@testable import MuralKit

@Suite("Geometria dos traços de tinta")
struct InkGeometryTests {
    private func stroke(_ points: [BoardPoint], width: Double = 2) -> InkStroke {
        InkStroke(points: points, width: width, color: .black, tool: .pen)
    }

    private func point(_ x: Double, _ y: Double) -> BoardPoint {
        BoardPoint(x: x, y: y)
    }

    // MARK: Caixa

    @Test("A caixa de um traço soma metade da largura para cada lado; sem pontos não há caixa")
    func boundingRectIncludesHalfWidth() {
        let rect = InkGeometry.boundingRect(of: stroke([point(10, 20), point(30, 5)], width: 4))
        #expect(rect == BoardRect(x: 8, y: 3, width: 24, height: 19))
        #expect(InkGeometry.boundingRect(of: stroke([point(7, 7)], width: 6)) == BoardRect(x: 4, y: 4, width: 6, height: 6), "um pingo")
        #expect(InkGeometry.boundingRect(of: stroke([])) == nil)
    }

    @Test("A caixa de vários traços é a união das caixas, ignorando os vazios")
    func boundingRectOfManyIsUnion() {
        let strokes = [stroke([point(10, 10), point(20, 20)]), stroke([]), stroke([point(100, 5), point(110, 50)], width: 10)]
        #expect(InkGeometry.boundingRect(of: strokes) == BoardRect(x: 9, y: 0, width: 106, height: 55))
        #expect(InkGeometry.boundingRect(of: [stroke([])]) == nil)
        #expect(InkGeometry.boundingRect(of: [InkStroke]()) == nil)
    }

    // MARK: Redução

    @Test("Reduzir escolhe pontos a intervalos iguais, com o primeiro e o último")
    func downsampledKeepsEnds() {
        let points = (0..<10).map { point(Double($0), 0) }
        #expect(InkGeometry.downsampled(points, toAtMost: 4).map(\.x) == [0, 3, 6, 9])
        #expect(InkGeometry.downsampled(points, toAtMost: 10) == points)
        #expect(InkGeometry.downsampled(points, toAtMost: 1) == [points[0]])
        #expect(InkGeometry.downsampled(points, toAtMost: 0).isEmpty)
    }

    // MARK: Apagador

    @Test("Distância do ponto ao traço: até o segmento mais perto, até o pingo, e infinita sem pontos")
    func distanceToPolyline() {
        let line = stroke([point(0, 0), point(10, 0), point(10, 10)])
        #expect(InkGeometry.distance(from: point(5, 3), to: line) == 3, "acima do primeiro segmento")
        #expect(InkGeometry.distance(from: point(13, 14), to: line) == 5, "além do fim, mede até a ponta")
        #expect(InkGeometry.distance(from: point(-3, -4), to: line) == 5, "antes do começo, mede até a ponta")
        #expect(InkGeometry.distance(from: point(10, 5), to: line) == 0, "em cima da linha")
        #expect(InkGeometry.distance(from: point(4, 5), to: stroke([point(1, 1)])) == 5)
        #expect(InkGeometry.distance(from: point(4, 5), to: stroke([])) == .infinity)
    }

    @Test("O apagador encosta no traço até o raio mais metade da largura, contando a borda")
    func eraserReach() {
        let low = InkStroke(points: [point(0, 0), point(10, 0)], width: 2, color: .black, tool: .pen)
        let high = InkStroke(points: [point(0, 10), point(10, 10)], width: 2, color: .black, tool: .pen)
        let wide = InkStroke(points: [point(0, 20), point(10, 20)], width: 20, color: .black, tool: .highlighter)
        let strokes = [low, high, wide, stroke([])]

        #expect(InkGeometry.strokes(near: point(5, 3), within: 2, among: strokes) == [low.id], "3 = raio 2 + meia largura 1")
        #expect(InkGeometry.strokes(near: point(5, 3), within: 1, among: strokes).isEmpty)
        #expect(InkGeometry.strokes(near: point(5, 5), within: 4, among: strokes) == [low.id, high.id])
        #expect(InkGeometry.strokes(near: point(5, 12), within: 0, among: strokes) == [wide.id], "a linha larga encosta pela borda")
        #expect(InkGeometry.strokes(near: point(5, 3), within: -.infinity, among: strokes).isEmpty, "raio inválido é a ponta exata")
        #expect(InkGeometry.strokes(near: point(.nan, 0), within: 100, among: strokes).isEmpty)
    }

    // MARK: Suavização

    @Test("Suavizar uma quina dá os pontos conferíveis da Catmull-Rom e passa por todos os pontos do gesto")
    func smoothedCornerMatchesCatmullRom() {
        let corner = [point(0, 0), point(10, 0), point(10, 10)]
        #expect(
            InkGeometry.smoothed(corner, spacing: 5)
                == [point(0, 0), point(5, -0.625), point(10, 0), point(10.625, 5), point(10, 10)])
    }

    @Test("Numa reta, a suavização fica na reta, avança sempre e amostra a cerca de 2 pontos")
    func smoothedLineStaysStraight() {
        let line = [point(0, 0), point(10, 0), point(10, 0), point(20, 0)]
        let smooth = InkGeometry.smoothed(line)
        #expect(smooth.count == 11, "dois trechos de 10 pontos, 5 amostras cada, mais o último ponto; o repetido sai")
        #expect(smooth.allSatisfy { $0.y == 0 })
        #expect(zip(smooth, smooth.dropFirst()).allSatisfy { $0.x < $1.x })
        #expect(smooth.first == point(0, 0) && smooth[5] == point(10, 0) && smooth.last == point(20, 0))
    }

    @Test("Suavizar respeita o teto de pontos: o passo cresce, e o que já chega cheio só é reduzido")
    func smoothedRespectsMaximum() {
        let zigzag = (0..<50).map { point(Double($0) * 10, $0.isMultiple(of: 2) ? 0 : 10) }
        let capped = InkGeometry.smoothed(zigzag, spacing: 0.5, maximumPoints: 120)
        #expect(capped.count <= 120)
        #expect(capped.count > zigzag.count, "ainda sobra espaço para curvas")
        #expect(capped.first == zigzag.first && capped.last == zigzag.last)

        let full = InkGeometry.smoothed(zigzag, maximumPoints: 20)
        #expect(full == InkGeometry.downsampled(zigzag, toAtMost: 20))
    }

    @Test("Menos de 3 pontos, passo inválido ou pontos inválidos não quebram a suavização")
    func smoothedEdgeCases() {
        #expect(InkGeometry.smoothed([]).isEmpty)
        #expect(InkGeometry.smoothed([point(1, 1)]) == [point(1, 1)])
        #expect(InkGeometry.smoothed([point(1, 1), point(1, 1), point(5, 5)]) == [point(1, 1), point(5, 5)])
        let corner = [point(0, 0), point(10, 0), point(10, 10)]
        #expect(InkGeometry.smoothed(corner, spacing: 0) == corner)
        #expect(InkGeometry.smoothed(corner, spacing: .nan) == corner)
        let invalid = [point(0, 0), point(.nan, 3), point(10, 0), point(.infinity, 1), point(10, 10)]
        #expect(InkGeometry.smoothed(invalid, spacing: 5) == InkGeometry.smoothed(corner, spacing: 5), "os inválidos saem antes")
        let far = [point(0, 0), point(1e308, 0), point(1e308, 1e308)]
        #expect(InkGeometry.smoothed(far).count <= InkStroke.maximumPoints, "coordenadas enormes não estouram a conta")
    }

    // MARK: Simplificação

    @Test("Simplificar tira o tremor menor que a tolerância e mantém as quinas")
    func simplifiedRemovesJitterKeepsCorners() {
        let jitter = [point(0, 0), point(1, 0.1), point(2, -0.1), point(3, 0.05), point(4, 0)]
        #expect(InkGeometry.simplified(jitter, tolerance: 0.5) == [point(0, 0), point(4, 0)])
        let peak = [point(0, 0), point(5, 5), point(10, 0)]
        #expect(InkGeometry.simplified(peak, tolerance: 1) == peak)
        let square = [point(0, 0), point(5, 0.2), point(10, 0), point(10, 5), point(10, 10), point(5, 10), point(0, 10)]
        #expect(InkGeometry.simplified(square, tolerance: 0.5) == [point(0, 0), point(10, 0), point(10, 10), point(0, 10)])
    }

    @Test("Um gesto lento, com pontos quase no mesmo lugar, vira poucos pontos sem perder as pontas")
    func simplifiedCollapsesSlowGesture() {
        let slow = [point(0, 0), point(0.1, 0), point(0.2, 0.1), point(0.3, 0), point(10, 0)]
        #expect(InkGeometry.simplified(slow, tolerance: 0.5) == [point(0, 0), point(10, 0)])

        // 20 mil pontos de um gesto longo e trêmulo cabem em muito menos.
        let long = (0..<20_000).map { point(Double($0) * 0.05, $0.isMultiple(of: 2) ? 0 : 0.1) }
        let simplified = InkGeometry.simplified(long, tolerance: 0.5)
        #expect(simplified.count < 200)
        #expect(simplified.first == long.first && simplified.last == long.last)
    }

    @Test("Tolerância inválida devolve os pontos como vieram")
    func simplifiedInvalidTolerance() {
        let points = [point(0, 0), point(1, 0.1), point(2, 0)]
        #expect(InkGeometry.simplified(points, tolerance: 0) == points)
        #expect(InkGeometry.simplified(points, tolerance: -1) == points)
        #expect(InkGeometry.simplified(points, tolerance: .nan) == points)
        #expect(InkGeometry.simplified([point(0, 0), point(3, 3)], tolerance: 1) == [point(0, 0), point(3, 3)])
    }
}
