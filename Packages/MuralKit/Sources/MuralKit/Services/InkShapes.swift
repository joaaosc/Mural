import Foundation

/// As formas do menu Desenhar (linha, seta, retângulo, elipse e curva) como a linha central de um traço comum.
///
/// O mural guarda só traços (`InkStroke`): uma forma vira a lista de pontos que a desenha, sem campo novo no arquivo, e o
/// apagador e o desfazer tratam a forma inteira como um traço. Como o desenho suaviza todo traço com uma Catmull-Rom
/// (`InkGeometry.smoothed`), um retângulo com só os quatro cantos sairia redondo e estufado; por isso cada quina ganha dois
/// "alfinetes", pontos a `pin` dela em cada aresta: entre pontos alinhados a Catmull-Rom é reta, e só o trecho de 1 pt junto
/// à quina se curva (menos de 0,3 pt de desvio). Poucos pontos por forma deixam o `board.json` pequeno; o apagador mede a
/// distância até os segmentos, não até os pontos. A forma não deve passar por `InkGeometry.simplified`, que tiraria os
/// alfinetes de novo.
public enum InkShapes {
    /// As formas, na ordem do menu.
    public enum Kind: String, CaseIterable, Identifiable, Sendable {
        case line, arrow, rectangle, ellipse, curve

        public var id: Self { self }
    }

    /// Distância entre as amostras da elipse e da curva, em pontos do mural: a suavização preenche o meio sem desviar da curva.
    public static let defaultSpacing = 4.0
    /// Distância dos alfinetes até cada quina das formas retas, em pontos do mural.
    public static let pin = 1.0
    /// Abaixo disto (em pontos do mural) o arrasto foi um clique: nenhuma forma.
    public static let minimumExtent = 2.0
    /// Ângulo de cada aba da ponta da seta em relação à haste, em graus.
    public static let arrowHeadAngle = 28.0

    // MARK: Formas

    /// Linha reta de `start` a `end`.
    public static func line(from start: BoardPoint, to end: BoardPoint) -> [BoardPoint] {
        guard isFinite(start, end), distance(start, end) >= minimumExtent else { return [] }
        // Dois pontos já são uma reta: a suavização não mexe em traço com menos de três.
        return [start, end]
    }

    /// Seta de `start` a `end`: a haste e as duas abas da ponta num traço só (vai até uma aba, volta à ponta e segue para a
    /// outra). A aba nunca passa de metade da haste, para uma seta curta não virar só ponta.
    public static func arrow(from start: BoardPoint, to end: BoardPoint, headLength: Double) -> [BoardPoint] {
        guard isFinite(start, end), headLength.isFinite else { return [] }
        let length = distance(start, end)
        guard length >= minimumExtent else { return [] }
        let head = min(max(headLength, 0), length / 2)
        // Direção de volta, da ponta para a origem, girada para cada lado.
        let back = atan2(start.y - end.y, start.x - end.x)
        let spread = arrowHeadAngle * .pi / 180
        let left = BoardPoint(x: end.x + head * cos(back + spread), y: end.y + head * sin(back + spread))
        let right = BoardPoint(x: end.x + head * cos(back - spread), y: end.y + head * sin(back - spread))
        return pinned([start, end, left, end, right])
    }

    /// Retângulo com cantos opostos em `corner` e `oppositeCorner`, fechado (o último ponto é o primeiro).
    public static func rectangle(from corner: BoardPoint, to oppositeCorner: BoardPoint) -> [BoardPoint] {
        guard isFinite(corner, oppositeCorner) else { return [] }
        let minX = min(corner.x, oppositeCorner.x)
        let maxX = max(corner.x, oppositeCorner.x)
        let minY = min(corner.y, oppositeCorner.y)
        let maxY = max(corner.y, oppositeCorner.y)
        guard maxX - minX >= minimumExtent || maxY - minY >= minimumExtent else { return [] }
        let vertices = [
            BoardPoint(x: minX, y: minY), BoardPoint(x: maxX, y: minY), BoardPoint(x: maxX, y: maxY),
            BoardPoint(x: minX, y: maxY), BoardPoint(x: minX, y: minY),
        ]
        return pinned(vertices, closed: true)
    }

    /// Elipse inscrita no retângulo de cantos `corner` e `oppositeCorner`, fechada.
    public static func ellipse(
        from corner: BoardPoint, to oppositeCorner: BoardPoint, spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
        guard isFinite(corner, oppositeCorner) else { return [] }
        let radiusX = abs(oppositeCorner.x - corner.x) / 2
        let radiusY = abs(oppositeCorner.y - corner.y) / 2
        guard 2 * max(radiusX, radiusY) >= minimumExtent else { return [] }
        let center = BoardPoint(x: (corner.x + oppositeCorner.x) / 2, y: (corner.y + oppositeCorner.y) / 2)
        // Amostras a ângulos iguais andam mais rápido onde a elipse é mais comprida (até `raio maior × passo`): contar pela
        // circunferência do raio maior garante vizinhos a no máximo `spacing` em toda a volta.
        let count = sampleCount(length: 2 * Double.pi * max(radiusX, radiusY), spacing: spacing, minimum: 24)
        var points: [BoardPoint] = []
        points.reserveCapacity(count + 1)
        for index in 0..<count {
            let angle = 2 * Double.pi * Double(index) / Double(count)
            points.append(BoardPoint(x: center.x + radiusX * cos(angle), y: center.y + radiusY * sin(angle)))
        }
        points.append(points[0])
        return points
    }

    /// Curva de Bézier quadrática de `start` a `end`, puxada por `control`.
    public static func quadraticCurve(
        from start: BoardPoint, control: BoardPoint, to end: BoardPoint, spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
        guard isFinite(start, control, end) else { return [] }
        // A poligonal de controle é sempre mais longa que a curva: amostrar por ela nunca deixa vizinhos longe demais.
        let bound = distance(start, control) + distance(control, end)
        guard bound >= minimumExtent else { return [] }
        // Contagem par: o meio da curva (t = ½, o ápice da curva da ferramenta Curva) é sempre um ponto guardado. No teto de
        // pontos ela arredonda para baixo, para os `count + 1` pontos continuarem cabendo num traço.
        let sampled = sampleCount(length: bound, spacing: spacing, minimum: 8)
        let count = sampled.isMultiple(of: 2) ? sampled : (sampled + 1 < InkStroke.maximumPoints ? sampled + 1 : sampled - 1)
        return (0...count).map { index in
            let t = Double(index) / Double(count)
            let u = 1 - t
            return BoardPoint(
                x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
        }
    }

    // MARK: Shift

    /// Com Shift o retângulo vira quadrado e a elipse, círculo: o canto oposto anda até o lado maior, na mesma direção.
    public static func squaredCorner(from corner: BoardPoint, to point: BoardPoint) -> BoardPoint {
        let dx = point.x - corner.x
        let dy = point.y - corner.y
        let side = max(abs(dx), abs(dy))
        return BoardPoint(x: corner.x + (dx < 0 ? -side : side), y: corner.y + (dy < 0 ? -side : side))
    }

    /// Com Shift a linha e a seta param no ângulo múltiplo de 45° mais perto, com o mesmo comprimento.
    public static func snappedEnd(from start: BoardPoint, to point: BoardPoint) -> BoardPoint {
        let length = distance(start, point)
        guard length > 0 else { return point }
        let step = Double.pi / 4
        let angle = (atan2(point.y - start.y, point.x - start.x) / step).rounded() * step
        return BoardPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle))
    }

    // MARK: Pontos

    /// Os vértices da poligonal com dois alfinetes em cada quina (a `pin` dela, um em cada aresta), para a suavização do
    /// desenho manter a quina viva. Em aresta curta demais (menos de três alfinetes de comprimento) o alfinete sai: a quina
    /// fica um pouco mais redonda, sem cruzar a aresta. Numa poligonal fechada (`closed`, o último vértice é o primeiro) a
    /// primeira quina também ganha alfinetes, nas duas pontas da lista.
    static func pinned(_ vertices: [BoardPoint], closed: Bool = false) -> [BoardPoint] {
        guard vertices.count > 2 else { return vertices }
        func toward(_ from: BoardPoint, _ to: BoardPoint) -> BoardPoint? {
            let length = distance(from, to)
            guard length >= 3 * pin else { return nil }
            return BoardPoint(x: from.x + (to.x - from.x) * pin / length, y: from.y + (to.y - from.y) * pin / length)
        }
        let last = vertices.count - 1
        var points: [BoardPoint] = [vertices[0]]
        if closed, let after = toward(vertices[0], vertices[1]) { points.append(after) }
        for index in 1..<last {
            if let before = toward(vertices[index], vertices[index - 1]) { points.append(before) }
            points.append(vertices[index])
            if let after = toward(vertices[index], vertices[index + 1]) { points.append(after) }
        }
        if closed, let before = toward(vertices[last], vertices[last - 1]) { points.append(before) }
        points.append(vertices[last])
        return points
    }

    private static func isFinite(_ points: BoardPoint...) -> Bool {
        points.allSatisfy { $0.x.isFinite && $0.y.isFinite }
    }

    private static func sampleCount(length: Double, spacing: Double, minimum: Int) -> Int {
        let step = spacing.isFinite && spacing > 0 ? spacing : defaultSpacing
        let wanted = (length / step).rounded(.up)
        guard wanted.isFinite else { return minimum }
        return min(max(Int(wanted), minimum), InkStroke.maximumPoints - 1)
    }

    private static func distance(_ a: BoardPoint, _ b: BoardPoint) -> Double {
        hypot(b.x - a.x, b.y - a.y)
    }
}
