import Foundation

/// As formas do menu Desenhar (linha, seta, retângulo, elipse e curva) como a linha central de um traço comum.
///
/// O mural guarda só traços (`InkStroke`): uma forma vira a lista de pontos que a desenha, sem campo novo no arquivo, e o
/// apagador e o desfazer tratam a forma inteira como um traço. Como o desenho suaviza todo traço com uma Catmull-Rom
/// (`InkGeometry.smoothed`), um retângulo com só os quatro cantos sairia redondo e estufado; por isso cada aresta reta é
/// densificada (um ponto a cada `spacing`), e a curva passa colada nela, desviando na quina menos que o espaçamento. A forma
/// não deve passar por `InkGeometry.simplified`, que tiraria esses pontos de novo.
public enum InkShapes {
    /// As formas, na ordem do menu.
    public enum Kind: String, CaseIterable, Identifiable, Sendable {
        case line, arrow, rectangle, ellipse, curve

        public var id: Self { self }
    }

    /// Distância entre os pontos das arestas, em pontos do mural: a mesma das amostras da suavização.
    public static let defaultSpacing = 2.0
    /// Abaixo disto (em pontos do mural) o arrasto foi um clique: nenhuma forma.
    public static let minimumExtent = 2.0
    /// Ângulo de cada aba da ponta da seta em relação à haste, em graus.
    public static let arrowHeadAngle = 28.0

    // MARK: Formas

    /// Linha reta de `start` a `end`.
    public static func line(from start: BoardPoint, to end: BoardPoint, spacing: Double = defaultSpacing) -> [BoardPoint] {
        guard distance(start, end) >= minimumExtent else { return [] }
        return densified([start, end], spacing: spacing)
    }

    /// Seta de `start` a `end`: a haste e as duas abas da ponta num traço só (vai até uma aba, volta à ponta e segue para a
    /// outra). A aba nunca passa de metade da haste, para uma seta curta não virar só ponta.
    public static func arrow(
        from start: BoardPoint, to end: BoardPoint, headLength: Double, spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
        let length = distance(start, end)
        guard length >= minimumExtent else { return [] }
        let head = min(max(headLength, 0), length / 2)
        // Direção de volta, da ponta para a origem, girada para cada lado.
        let back = atan2(start.y - end.y, start.x - end.x)
        let spread = arrowHeadAngle * .pi / 180
        let left = BoardPoint(x: end.x + head * cos(back + spread), y: end.y + head * sin(back + spread))
        let right = BoardPoint(x: end.x + head * cos(back - spread), y: end.y + head * sin(back - spread))
        return densified([start, end, left, end, right], spacing: spacing)
    }

    /// Retângulo com cantos opostos em `corner` e `oppositeCorner`, fechado (o último ponto é o primeiro).
    public static func rectangle(
        from corner: BoardPoint, to oppositeCorner: BoardPoint, spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
        let minX = min(corner.x, oppositeCorner.x)
        let maxX = max(corner.x, oppositeCorner.x)
        let minY = min(corner.y, oppositeCorner.y)
        let maxY = max(corner.y, oppositeCorner.y)
        guard maxX - minX >= minimumExtent || maxY - minY >= minimumExtent else { return [] }
        let vertices = [
            BoardPoint(x: minX, y: minY), BoardPoint(x: maxX, y: minY), BoardPoint(x: maxX, y: maxY),
            BoardPoint(x: minX, y: maxY), BoardPoint(x: minX, y: minY),
        ]
        return densified(vertices, spacing: spacing)
    }

    /// Elipse inscrita no retângulo de cantos `corner` e `oppositeCorner`, fechada.
    public static func ellipse(
        from corner: BoardPoint, to oppositeCorner: BoardPoint, spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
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
        // A poligonal de controle é sempre mais longa que a curva: amostrar por ela nunca deixa vizinhos longe demais.
        let bound = distance(start, control) + distance(control, end)
        guard bound >= minimumExtent else { return [] }
        let count = sampleCount(length: bound, spacing: spacing, minimum: 8)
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

    /// A poligonal com, no máximo, `spacing` entre pontos vizinhos, mantendo os vértices exatos. O total nunca passa de
    /// `InkStroke.maximumPoints`: numa forma enorme o espaçamento cresce.
    static func densified(_ vertices: [BoardPoint], spacing: Double) -> [BoardPoint] {
        guard let first = vertices.first else { return [] }
        guard vertices.count > 1 else { return [first] }
        var total = 0.0
        for index in 1..<vertices.count { total += distance(vertices[index - 1], vertices[index]) }
        let room = Double(max(InkStroke.maximumPoints - vertices.count, 1))
        let step = max(spacing.isFinite && spacing > 0 ? spacing : defaultSpacing, total / room)
        var points: [BoardPoint] = []
        points.reserveCapacity(min(Int(total / step) + vertices.count, InkStroke.maximumPoints))
        for index in 1..<vertices.count {
            let from = vertices[index - 1]
            let to = vertices[index]
            let pieces = max(1, Int((distance(from, to) / step).rounded(.up)))
            for piece in 0..<pieces {
                let t = Double(piece) / Double(pieces)
                points.append(BoardPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            }
        }
        points.append(vertices[vertices.count - 1])
        return points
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
