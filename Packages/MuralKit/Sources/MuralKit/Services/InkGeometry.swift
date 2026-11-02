import Foundation

/// Contas de geometria dos traços de tinta, puras e independentes da interface: a caixa que um traço ocupa no mural, o que o
/// apagador encosta, a suavização do gesto e a redução de pontos que mantém o arquivo pequeno.
///
/// A ordem pensada para um gesto é: `simplified` (tira o tremor e os pontos repetidos de um gesto lento), depois `smoothed`
/// (curva por todos os pontos que ficaram, com amostras a cada ~2 pontos) e então `Board.addStroke`, que normaliza.
public enum InkGeometry {
    /// A caixa que contém o traço inteiro: a linha central mais metade da largura para cada lado (a ponta redonda da linha passa
    /// do último ponto). `nil` para um traço sem pontos.
    public static func boundingRect(of stroke: InkStroke) -> BoardRect? {
        guard let first = stroke.points.first else { return nil }
        var minX = first.x
        var minY = first.y
        var maxX = first.x
        var maxY = first.y
        for point in stroke.points.dropFirst() {
            minX = min(minX, point.x)
            minY = min(minY, point.y)
            maxX = max(maxX, point.x)
            maxY = max(maxY, point.y)
        }
        let half = max(stroke.width, 0) / 2
        return BoardRect(x: minX - half, y: minY - half, width: maxX - minX + 2 * half, height: maxY - minY + 2 * half)
    }

    /// A caixa que contém todos os traços; `nil` quando nenhum tem pontos.
    public static func boundingRect(of strokes: [InkStroke]) -> BoardRect? {
        var union: BoardRect?
        for stroke in strokes {
            guard let rect = boundingRect(of: stroke) else { continue }
            guard let current = union else {
                union = rect
                continue
            }
            let minX = min(current.minX, rect.minX)
            let minY = min(current.minY, rect.minY)
            union = BoardRect(
                x: minX, y: minY, width: max(current.maxX, rect.maxX) - minX, height: max(current.maxY, rect.maxY) - minY)
        }
        return union
    }

    /// No máximo `limit` pontos escolhidos a intervalos iguais ao longo da lista, sempre com o primeiro e o último: o traço
    /// perde detalhe, mas não perde o fim, como perderia se fosse cortado. Com `limit` menor que 2 só cabe o primeiro ponto.
    public static func downsampled(_ points: [BoardPoint], toAtMost limit: Int) -> [BoardPoint] {
        guard points.count > limit else { return points }
        guard limit >= 2 else { return limit == 1 ? [points[0]] : [] }
        let last = points.count - 1
        var result: [BoardPoint] = []
        result.reserveCapacity(limit)
        for step in 0..<limit {
            // A conta em inteiros dá índices exatos e crescentes, com o último caindo em `last`.
            result.append(points[step * last / (limit - 1)])
        }
        return result
    }

    // MARK: Apagador

    /// A menor distância do ponto até a linha central do traço (os segmentos entre pontos seguidos). Um traço de um ponto só é
    /// um pingo, e a distância é até ele; um traço sem pontos fica infinitamente longe.
    public static func distance(from point: BoardPoint, to stroke: InkStroke) -> Double {
        squaredDistance(from: point, to: stroke.points, stoppingBelow: 0).squareRoot()
    }

    /// Os traços que o apagador encosta: a linha central passa a até `radius` mais metade da largura do traço. Um raio inválido
    /// (negativo, NaN) conta como 0, a ponta exata do apagador.
    public static func strokes(near point: BoardPoint, within radius: Double, among strokes: [InkStroke]) -> Set<UUID> {
        guard point.x.isFinite, point.y.isFinite else { return [] }
        let reach = radius.isFinite && radius > 0 ? radius : 0
        var touched = Set<UUID>()
        for stroke in strokes {
            let limit = reach + max(stroke.width, 0) / 2
            let squaredLimit = limit * limit
            if squaredDistance(from: point, to: stroke.points, stoppingBelow: squaredLimit) <= squaredLimit {
                touched.insert(stroke.id)
            }
        }
        return touched
    }

    // MARK: Suavização

    /// A linha que passa por todos os pontos do gesto, com curvas no lugar das quinas: uma Catmull-Rom uniforme, amostrada a
    /// cerca de `spacing` pontos ao longo de cada trecho (a amostra é por parâmetro, não por comprimento exato).
    ///
    /// Pontos inválidos (NaN, infinito) e pontos seguidos repetidos saem antes. Com menos de 3 pontos não há curva a fazer e a
    /// lista volta assim. O resultado nunca passa de `maximumPoints`: se o gesto é longo, o espaçamento cresce; se já chega com
    /// pontos demais, só é reduzido (`downsampled`). A curva pode passar um pouco para fora dos pontos nas quinas, e a
    /// normalização prende em 0 o que sair do mural.
    public static func smoothed(
        _ points: [BoardPoint], spacing: Double = 2, maximumPoints: Int = InkStroke.maximumPoints
    ) -> [BoardPoint] {
        let points = cleaned(points)
        guard points.count >= 3, spacing.isFinite, spacing > 0 else { return downsampled(points, toAtMost: maximumPoints) }
        // Cada trecho gera pelo menos uma amostra (o próprio ponto), então só sobra espaço para curvas se a lista cabe com folga.
        guard points.count < maximumPoints else { return downsampled(points, toAtMost: maximumPoints) }

        var length = 0.0
        for index in 1..<points.count {
            length += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y)
        }
        // Com `ceil(trecho / passo)` amostras por trecho, o total fica abaixo de comprimento / passo + trechos + 1: o passo cresce
        // até esse total caber no teto.
        let room = maximumPoints - points.count
        let step = max(spacing, length / Double(room))

        var result: [BoardPoint] = []
        for index in 0..<(points.count - 1) {
            let p0 = points[max(index - 1, 0)]
            let p1 = points[index]
            let p2 = points[index + 1]
            let p3 = points[min(index + 2, points.count - 1)]
            // Coordenadas enormes podem dar comprimento infinito; aí o trecho fica só com o próprio ponto.
            let ratio = (hypot(p2.x - p1.x, p2.y - p1.y) / step).rounded(.up)
            let samples = ratio.isFinite ? max(1, Int(min(ratio, Double(room)))) : 1
            for sample in 0..<samples {
                result.append(catmullRom(p0, p1, p2, p3, t: Double(sample) / Double(samples)))
            }
        }
        result.append(points[points.count - 1])
        // A conta acima já cabe no teto; a redução só protege de um arredondamento no limite.
        return downsampled(result, toAtMost: maximumPoints)
    }

    // MARK: Simplificação

    /// Menos pontos com o mesmo desenho, dentro de `tolerance` pontos do mural: primeiro sai quem está a menos de `tolerance` do
    /// último ponto mantido (um gesto lento repete quase o mesmo lugar), depois um Douglas-Peucker mantém só os pontos que se
    /// afastam mais de `tolerance` da reta entre os vizinhos mantidos. O primeiro e o último ponto ficam sempre.
    ///
    /// Uma tolerância inválida (zero, negativa, NaN) devolve os pontos como vieram.
    public static func simplified(_ points: [BoardPoint], tolerance: Double) -> [BoardPoint] {
        guard points.count > 2, tolerance.isFinite, tolerance > 0 else { return points }
        let squaredTolerance = tolerance * tolerance

        // 1. Distância radial: barata e linear, tira o grosso de um gesto lento antes da etapa mais cara.
        var radial: [BoardPoint] = [points[0]]
        for point in points.dropFirst().dropLast() where squaredLength(point, radial[radial.count - 1]) > squaredTolerance {
            radial.append(point)
        }
        radial.append(points[points.count - 1])
        guard radial.count > 2 else { return radial }

        // 2. Douglas-Peucker com pilha, sem recursão: um traço longo não estoura a pilha de chamadas.
        var keep = [Bool](repeating: false, count: radial.count)
        keep[0] = true
        keep[radial.count - 1] = true
        var pending = [(first: 0, last: radial.count - 1)]
        while let range = pending.popLast() {
            let first = range.first
            let last = range.last
            guard last - first > 1 else { continue }
            var farthest = first
            var farthestDistance = 0.0
            for index in (first + 1)..<last {
                let distance = squaredDistance(from: radial[index], toSegment: radial[first], radial[last])
                if distance > farthestDistance {
                    farthest = index
                    farthestDistance = distance
                }
            }
            guard farthestDistance > squaredTolerance else { continue }
            keep[farthest] = true
            pending.append((first, farthest))
            pending.append((farthest, last))
        }
        return radial.indices.filter { keep[$0] }.map { radial[$0] }
    }

    // MARK: Interno

    /// Um ponto da curva de Catmull-Rom uniforme entre `p1` (t = 0) e `p2` (t = 1), com `p0` e `p3` como vizinhos.
    static func catmullRom(_ p0: BoardPoint, _ p1: BoardPoint, _ p2: BoardPoint, _ p3: BoardPoint, t: Double) -> BoardPoint {
        // No começo do trecho a curva está no próprio ponto do gesto; devolvê-lo direto evita qualquer erro de conta.
        guard t != 0 else { return p1 }
        let t2 = t * t
        let t3 = t2 * t
        func axis(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
            0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (3 * b - a - 3 * c + d) * t3)
        }
        return BoardPoint(x: axis(p0.x, p1.x, p2.x, p3.x), y: axis(p0.y, p1.y, p2.y, p3.y))
    }

    /// A lista sem pontos inválidos e sem pontos seguidos iguais: um trecho de comprimento zero não tem direção para a curva, e
    /// um ponto NaN contaminaria todas as contas do trecho.
    private static func cleaned(_ points: [BoardPoint]) -> [BoardPoint] {
        var result: [BoardPoint] = []
        result.reserveCapacity(points.count)
        for point in points where point.x.isFinite && point.y.isFinite && result.last != point {
            result.append(point)
        }
        return result
    }

    /// O quadrado da menor distância do ponto à polilinha; para assim que encontra um trecho abaixo de `threshold` (quem só quer
    /// saber se encosta não precisa do mínimo exato).
    private static func squaredDistance(from point: BoardPoint, to points: [BoardPoint], stoppingBelow threshold: Double) -> Double {
        guard let first = points.first else { return .infinity }
        guard points.count > 1 else { return squaredLength(point, first) }
        var best = Double.infinity
        for index in 1..<points.count {
            best = min(best, squaredDistance(from: point, toSegment: points[index - 1], points[index]))
            if best <= threshold { break }
        }
        return best
    }

    /// O quadrado da distância do ponto ao segmento de `start` a `end` (não à reta inteira: um traço que volta sobre si mesmo
    /// mede até o pedaço que existe).
    private static func squaredDistance(from point: BoardPoint, toSegment start: BoardPoint, _ end: BoardPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return squaredLength(point, start) }
        let projection = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
        let t = min(max(projection, 0), 1)
        return squaredLength(point, BoardPoint(x: start.x + t * dx, y: start.y + t * dy))
    }

    private static func squaredLength(_ lhs: BoardPoint, _ rhs: BoardPoint) -> Double {
        let dx = lhs.x - rhs.x
        let dy = lhs.y - rhs.y
        return dx * dx + dy * dy
    }
}
