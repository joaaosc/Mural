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
    /// Alças da curva a menos disto da corda (em pontos do mural) dão a reta: o arrasto que mal saiu da linha não a entorta.
    public static let straightTolerance = 0.5
    /// A altura do arco, em frações da corda, a partir da qual a alça solta da curva já está na posição de um arco sem inflexão
    /// (`followingHandle`).
    static let archRise = 0.25
    /// O maior número de intervalos entre as amostras de uma curva, somados os de todos os trechos dela: múltiplo de 3 (as alças
    /// a ⅓ e a ⅔ caem em pontos guardados) com os `count + 1` pontos cabendo num traço.
    static let maximumCurveSegments = (InkStroke.maximumPoints - 1) / 3 * 3
    /// O maior número de trechos de uma curva continuada com Return (`Draft.continued`): no teto, Return conclui a curva.
    public static let maximumCurvePieces = 32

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

    /// Curva de Bézier cúbica de `start` a `end` que passa por `first` a ⅓ do caminho e por `second` a ⅔ (as alças da ferramenta
    /// Curva). Com as duas alças a menos de `straightTolerance` da corda, sai a reta. A contagem de trechos é múltipla de 3, para
    /// os pontos a ⅓ e a ⅔ serem pontos guardados, e para no teto de pontos de um traço.
    public static func curve(
        from start: BoardPoint, through first: BoardPoint, _ second: BoardPoint, to end: BoardPoint,
        spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
        // Um clique não é curva. Com as pontas juntas a curva é um laço, e ele também precisa do tamanho mínimo.
        guard isFinite(start, first, second, end), extent(from: start, through: first, second, to: end) >= minimumExtent,
            let plan = cubicPlan(from: start, through: first, second, to: end, spacing: spacing)
        else { return [] }
        return (0...plan.segments).map { index in
            bezier(start, plan.control1, plan.control2, end, at: Double(index) / Double(plan.segments))
        }
    }

    /// A curva de vários trechos (a curva continuada com Return): cada trecho é a cúbica de `curve(from:through:_:to:)` e começa
    /// onde o anterior acaba, sem repetir o ponto da junção. Enquanto o total cabe num traço, cada trecho tem as amostras que teria
    /// sozinho; passando disso, cada um fica com 3 intervalos e reparte o resto do teto na proporção do que pediria, sempre em
    /// múltiplos de 3 (as alças de cada trecho continuam pontos guardados). Um trecho só é exatamente `curve(from:through:_:to:)`.
    /// Vazia com valor não finito ou se todos os trechos são um clique: um trecho encolhido no meio (uma junção levada até a
    /// vizinha) não apaga a curva.
    static func curve(
        through pieces: [(start: BoardPoint, first: BoardPoint, second: BoardPoint, end: BoardPoint)],
        spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
        guard pieces.count > 1 else {
            return pieces.first.map { curve(from: $0.start, through: $0.first, $0.second, to: $0.end, spacing: spacing) } ?? []
        }
        guard pieces.allSatisfy({ isFinite($0.start, $0.first, $0.second, $0.end) }),
            pieces.contains(where: { extent(from: $0.start, through: $0.first, $0.second, to: $0.end) >= minimumExtent })
        else { return [] }
        var plans: [(control1: BoardPoint, control2: BoardPoint, segments: Int)] = []
        for piece in pieces {
            guard let plan = cubicPlan(from: piece.start, through: piece.first, piece.second, to: piece.end, spacing: spacing)
            else { return [] }
            plans.append(plan)
        }
        let segments = shared(plans.map { $0.segments }, within: maximumCurveSegments)
        var points = [pieces[0].start]
        points.reserveCapacity(segments.reduce(1, +))
        for (index, piece) in pieces.enumerated() {
            let plan = plans[index]
            let count = segments[index]
            for step in 1...count {
                points.append(bezier(piece.start, plan.control1, plan.control2, piece.end, at: Double(step) / Double(count)))
            }
        }
        return points
    }

    /// O tamanho da curva para saber se ela é um clique: até onde ela vai a partir do começo, pelas pontas e pelas alças.
    private static func extent(
        from start: BoardPoint, through first: BoardPoint, _ second: BoardPoint, to end: BoardPoint
    ) -> Double {
        max(distance(start, end), distance(start, first), distance(start, second))
    }

    /// Os pontos de controle da cúbica pelas alças e quantos intervalos de amostra ela pede: múltiplo de 3 (as alças a ⅓ e a ⅔
    /// caem em pontos guardados), no teto de um traço. `nil` com ponto de controle não finito.
    private static func cubicPlan(
        from start: BoardPoint, through first: BoardPoint, _ second: BoardPoint, to end: BoardPoint, spacing: Double
    ) -> (control1: BoardPoint, control2: BoardPoint, segments: Int)? {
        let (control1, control2) = cubicControls(from: start, through: first, second, to: end)
        guard isFinite(control1, control2) else { return nil }
        // A velocidade da cúbica nunca passa de três vezes o maior lado da poligonal de controle: amostrar por essa conta deixa
        // vizinhos a no máximo `spacing`.
        let bound = 3 * max(distance(start, control1), distance(control1, control2), distance(control2, end))
        let wanted = sampleCount(length: bound, spacing: spacing, minimum: 12)
        return (control1, control2, min((wanted + 2) / 3 * 3, maximumCurveSegments))
    }

    /// As contagens pedidas (múltiplos de 3, ao menos 3 cada), se a soma cabe em `budget`; senão 3 para cada uma e o resto de
    /// `budget` repartido na proporção do que cada uma pediu além desses 3, arredondado para baixo em múltiplos de 3. A conta é
    /// inteira: a soma nunca passa de `budget`.
    private static func shared(_ wanted: [Int], within budget: Int) -> [Int] {
        let total = wanted.reduce(0, +)
        guard total > budget else { return wanted }
        let floor = 3 * wanted.count
        let room = max(budget - floor, 0)
        return wanted.map { 3 + ($0 - 3) * room / (total - floor) / 3 * 3 }
    }

    /// Os pontos de controle da cúbica que passa por `first` em t = ⅓ e por `second` em t = ⅔, de
    /// `27·H1 = 8A + 12·P1 + 6·P2 + B` e `27·H2 = A + 6·P1 + 12·P2 + 8B`. Com as duas alças junto da corda, os da reta.
    static func cubicControls(
        from start: BoardPoint, through first: BoardPoint, _ second: BoardPoint, to end: BoardPoint
    ) -> (BoardPoint, BoardPoint) {
        if distance(first, toSegmentFrom: start, to: end) < straightTolerance,
            distance(second, toSegmentFrom: start, to: end) < straightTolerance
        {
            return (lerp(start, end, 1.0 / 3), lerp(start, end, 2.0 / 3))
        }
        let control1 = BoardPoint(
            x: (-5 * start.x + 18 * first.x - 9 * second.x + 2 * end.x) / 6,
            y: (-5 * start.y + 18 * first.y - 9 * second.y + 2 * end.y) / 6)
        let control2 = BoardPoint(
            x: (2 * start.x - 9 * first.x + 18 * second.x - 5 * end.x) / 6,
            y: (2 * start.y - 9 * first.y + 18 * second.y - 5 * end.y) / 6)
        return (control1, control2)
    }

    /// Onde fica a alça de ⅔ da curva quando só a de ⅓ (`pinned`) foi arrastada: a curva é um arco com o ápice nela.
    ///
    /// Com o ápice na alça, a tangente ali é paralela à corda, e isso só acontece com o segundo ponto de controle sobre a reta
    /// da corda. Ele parte de ⅔ dela (a reta tem as alças a ⅓ e a ⅔: a alça solta não pula quando a outra é pega) e chega à
    /// ponta quando o arco sobe a `archRise` da corda: aí o arco desce até a ponta sem inflexão. A alça devolvida é o ponto dessa
    /// curva a ⅔ do caminho, e a curva pelas duas alças é ela mesma: pegar depois a alça solta não muda o desenho. Para a alça
    /// de ⅔ presa, a mesma conta vale com a curva ao contrário (`from` e `to` trocados).
    static func followingHandle(from start: BoardPoint, to end: BoardPoint, pinned: BoardPoint) -> BoardPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length2 = dx * dx + dy * dy
        // A altura da alça sobre a corda, em frações da corda; com as pontas juntas não há corda, e o arco já é "alto".
        let rise = length2 > 0 ? abs(dx * (pinned.y - start.y) - dy * (pinned.x - start.x)) / length2 : .infinity
        let along = 2.0 / 3 + min(1, rise / archRise) / 3
        let control2 = BoardPoint(x: start.x + along * dx, y: start.y + along * dy)
        let control1 = BoardPoint(
            x: (27 * pinned.x - 8 * start.x - 6 * control2.x - end.x) / 12,
            y: (27 * pinned.y - 8 * start.y - 6 * control2.y - end.y) / 12)
        return bezier(start, control1, control2, end, at: 2.0 / 3)
    }

    /// O ponto da cúbica de pontos de controle `p0`…`p3` em `t`.
    static func bezier(_ p0: BoardPoint, _ p1: BoardPoint, _ p2: BoardPoint, _ p3: BoardPoint, at t: Double) -> BoardPoint {
        let u = 1 - t
        let w0 = u * u * u
        let w1 = 3 * u * u * t
        let w2 = 3 * u * t * t
        let w3 = t * t * t
        return BoardPoint(
            x: w0 * p0.x + w1 * p1.x + w2 * p2.x + w3 * p3.x, y: w0 * p0.y + w1 * p1.y + w2 * p2.y + w3 * p3.y)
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

    static func isFinite(_ points: BoardPoint...) -> Bool {
        points.allSatisfy { $0.x.isFinite && $0.y.isFinite }
    }

    private static func sampleCount(length: Double, spacing: Double, minimum: Int) -> Int {
        let step = spacing.isFinite && spacing > 0 ? spacing : defaultSpacing
        let wanted = (length / step).rounded(.up)
        guard wanted.isFinite else { return minimum }
        return min(max(Int(wanted), minimum), InkStroke.maximumPoints - 1)
    }

    static func distance(_ a: BoardPoint, _ b: BoardPoint) -> Double {
        hypot(b.x - a.x, b.y - a.y)
    }

    /// A distância de `point` ao segmento de `start` a `end` (às pontas, fora dele).
    static func distance(_ point: BoardPoint, toSegmentFrom start: BoardPoint, to end: BoardPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length2 = dx * dx + dy * dy
        guard length2 > 0 else { return distance(start, point) }
        let t = min(max(((point.x - start.x) * dx + (point.y - start.y) * dy) / length2, 0), 1)
        return distance(BoardPoint(x: start.x + t * dx, y: start.y + t * dy), point)
    }

    static func lerp(_ a: BoardPoint, _ b: BoardPoint, _ t: Double) -> BoardPoint {
        BoardPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}

// MARK: Forma nas alças

extension InkShapes {
    /// Uma forma recém-desenhada que ainda aceita ajustes pelas alças, antes de virar traço: as pontas (ou dois cantos opostos)
    /// e, na curva, os dois pontos por onde ela passa. É só geometria, sem estilo: `points(arrowHeadLength:)` a transforma nos
    /// pontos do traço pelas funções das formas acima, e o mural nunca a guarda (o formato `.mural` não muda).
    ///
    /// A curva é a cúbica que passa por `through.0` a ⅓ do caminho e por `through.1` a ⅔ (`curve(from:through:_:to:)`). A alça
    /// ainda não arrastada acompanha a curva (`touched`, `followingHandle`): puxar uma só faz um arco com o ápice nela, puxar as
    /// duas para lados opostos faz um S. Return continua a curva (`continued`): ela ganha outro trecho, uma cúbica igual, que
    /// começa onde o anterior acaba, e todos continuam com as alças à mão até a forma ser concluída.
    public struct Draft: Sendable {
        /// Uma alça que o arrasto pode mover.
        public enum Handle: Hashable, Sendable {
            /// A ponta onde o desenho começou (linha, seta e curva) ou o canto onde ele começou (retângulo e elipse).
            case start
            /// A ponta onde o desenho terminou (na curva continuada, a do último trecho), ou o canto oposto ao do começo.
            case end
            /// O canto com o x do começo e o y do fim (retângulo e elipse).
            case startXEndY
            /// O canto com o x do fim e o y do começo (retângulo e elipse).
            case endXStartY
            /// O ponto por onde o trecho `piece` da curva passa a ⅓ do caminho (`second` falso) ou a ⅔ (`second` verdadeiro).
            case through(piece: Int, second: Bool)
            /// Na curva continuada, a junção onde o trecho `piece` começa e o anterior acaba (de 1 ao número de trechos − 1).
            case joint(piece: Int)

            /// O ponto por onde a curva passa a ⅓ do caminho (o do primeiro trecho).
            public static let firstThrough = Handle.through(piece: 0, second: false)
            /// O ponto por onde a curva passa a ⅔ do caminho (o do primeiro trecho).
            public static let secondThrough = Handle.through(piece: 0, second: true)

            /// As alças que ficam sobre a curva (as outras são pontas, junções e cantos).
            public var isCurveHandle: Bool {
                if case .through = self { return true }
                return false
            }
        }

        /// Uma alça e onde ela está, em pontos do mural.
        public struct HandlePoint: Hashable, Sendable {
            public let handle: Handle
            public let point: BoardPoint
        }

        /// Um trecho da curva: os pontos por onde ele passa a ⅓ e a ⅔ do caminho e quais deles a pessoa já arrastou (ficam presos
        /// onde ela os deixou; o outro acompanha a curva, `settle`). As pontas do trecho são junções da forma (`junction`).
        struct CurvePiece: Equatable, Sendable {
            var through: (BoardPoint, BoardPoint)
            var touched: (Bool, Bool)

            static func == (lhs: Self, rhs: Self) -> Bool {
                lhs.through == rhs.through && lhs.touched == rhs.touched
            }
        }

        public let kind: Kind
        public private(set) var start: BoardPoint
        public private(set) var end: BoardPoint
        /// Na curva continuada, as junções entre os trechos, em ordem (`junction`); vazio na curva de um trecho e nas outras
        /// formas.
        private(set) var joints: [BoardPoint] = []
        /// Os trechos da curva, do primeiro ao último (o de Return mais recente); vazio fora da curva.
        private(set) var pieces: [CurvePiece]

        /// Os pontos da curva a ⅓ e a ⅔ do caminho (os do primeiro trecho, na curva continuada); `nil` fora da curva.
        public var through: (BoardPoint, BoardPoint)? { pieces.first?.through }
        /// Quais alças da curva já foram arrastadas (as do primeiro trecho, na curva continuada): ficam presas onde a pessoa as
        /// deixou. A outra acompanha a curva.
        public var touched: (Bool, Bool) { pieces.first?.touched ?? (false, false) }
        /// Quantos trechos a curva tem (Return acrescenta um); zero nas outras formas.
        public var pieceCount: Int { pieces.count }

        /// A forma arrastada de `start` até `point`. Com `constrained` (Shift) a linha, a seta e a corda da curva param em
        /// ângulos de 45°, o retângulo vira quadrado e a elipse, círculo. A curva começa reta, com as alças a ⅓ e a ⅔.
        public init(_ kind: Kind, from start: BoardPoint, to point: BoardPoint, constrained: Bool = false) {
            self.kind = kind
            self.start = start
            switch kind {
            case .line, .arrow, .curve: end = constrained ? InkShapes.snappedEnd(from: start, to: point) : point
            case .rectangle, .ellipse: end = constrained ? InkShapes.squaredCorner(from: start, to: point) : point
            }
            pieces = kind == .curve ? [CurvePiece(through: (start, start), touched: (false, false))] : []
            if kind == .curve { settle(0) }
        }

        /// A junção `index` da curva: 0 é o começo, o número de trechos é o fim, e as do meio são onde um trecho acaba e o
        /// seguinte começa. O trecho `i` vai da junção `i` à `i + 1`.
        func junction(_ index: Int) -> BoardPoint {
            index == 0 ? start : index == pieces.count ? end : joints[index - 1]
        }

        /// A alça da junção `index`: o começo, uma junção do meio ou o fim da curva.
        private func junctionHandle(_ index: Int) -> Handle {
            index == 0 ? .start : index == pieces.count ? .end : .joint(piece: index)
        }

        private mutating func setJunction(_ index: Int, _ point: BoardPoint) {
            if index == 0 {
                start = point
            } else if index == pieces.count {
                end = point
            } else {
                joints[index - 1] = point
            }
        }

        /// As alças desta forma, na ordem em que o toque as procura num empate: na curva, as dela antes das pontas e das junções,
        /// e as do trecho mais novo (o que Return acabou de criar) antes das dos antigos; de cada trecho, o começo antes do fim.
        public var handles: [HandlePoint] {
            switch kind {
            case .line, .arrow:
                return [HandlePoint(handle: .start, point: start), HandlePoint(handle: .end, point: end)]
            case .rectangle, .ellipse:
                return [
                    HandlePoint(handle: .start, point: start),
                    HandlePoint(handle: .endXStartY, point: BoardPoint(x: end.x, y: start.y)),
                    HandlePoint(handle: .end, point: end),
                    HandlePoint(handle: .startXEndY, point: BoardPoint(x: start.x, y: end.y)),
                ]
            case .curve:
                guard let last = pieces.indices.last else { return [] }
                let bends = pieces.indices.reversed().flatMap { piece in
                    [
                        HandlePoint(handle: .through(piece: piece, second: false), point: pieces[piece].through.0),
                        HandlePoint(handle: .through(piece: piece, second: true), point: pieces[piece].through.1),
                    ]
                }
                // O começo e o fim do último trecho, depois o começo de cada um dos outros (o fim deles é o começo do seguinte).
                let junctions = [last, last + 1] + (0..<last).reversed()
                return bends + junctions.map { HandlePoint(handle: junctionHandle($0), point: junction($0)) }
            }
        }

        /// Onde fica a alça; `nil` se esta forma não a tem.
        public func point(of handle: Handle) -> BoardPoint? {
            handles.first { $0.handle == handle }?.point
        }

        /// A alça mais perto de `point`, a até `radius` dele; `nil` se nenhuma está tão perto.
        public func handle(near point: BoardPoint, within radius: Double) -> Handle? {
            guard InkShapes.isFinite(point), radius.isFinite else { return nil }
            var nearest: (handle: Handle, distance: Double)?
            for candidate in handles {
                let distance = InkShapes.distance(candidate.point, point)
                if distance <= radius, distance < (nearest?.distance ?? .infinity) {
                    nearest = (candidate.handle, distance)
                }
            }
            return nearest?.handle
        }

        /// A forma com `handle` levada até `point`. Com `constrained` (Shift) a ponta da linha e da seta anda em ângulos de 45° a
        /// partir da outra ponta, e a ponta ou a junção da curva, a partir da junção anterior (o começo, a partir da seguinte); o
        /// canto do retângulo e da elipse faz um quadrado ou um círculo com o canto oposto, e a alça da curva faz um arco simétrico
        /// no trecho dela. Mover uma ponta ou uma junção da curva gira e estica os trechos que se encontram nela sem mudar o
        /// desenho deles (`moveJunction`). Uma alça que a forma não tem, ou um ponto não finito, não muda nada.
        public func moving(_ handle: Handle, to point: BoardPoint, constrained: Bool) -> Draft {
            guard InkShapes.isFinite(point) else { return self }
            var draft = self
            switch (kind, handle) {
            case (.line, .start), (.arrow, .start):
                draft.start = constrained ? InkShapes.snappedEnd(from: end, to: point) : point
            case (.line, .end), (.arrow, .end):
                draft.end = constrained ? InkShapes.snappedEnd(from: start, to: point) : point
            case (.rectangle, .start), (.ellipse, .start):
                draft.start = constrained ? InkShapes.squaredCorner(from: end, to: point) : point
            case (.rectangle, .end), (.ellipse, .end):
                draft.end = constrained ? InkShapes.squaredCorner(from: start, to: point) : point
            case (.rectangle, .startXEndY), (.ellipse, .startXEndY):
                let corner = constrained ? InkShapes.squaredCorner(from: BoardPoint(x: end.x, y: start.y), to: point) : point
                draft.start.x = corner.x
                draft.end.y = corner.y
            case (.rectangle, .endXStartY), (.ellipse, .endXStartY):
                let corner = constrained ? InkShapes.squaredCorner(from: BoardPoint(x: start.x, y: end.y), to: point) : point
                draft.end.x = corner.x
                draft.start.y = corner.y
            case (.curve, .start):
                draft.moveJunction(0, to: point, constrained: constrained)
            case (.curve, .end):
                draft.moveJunction(pieces.count, to: point, constrained: constrained)
            case (.curve, .joint(let piece)) where piece >= 1 && piece < pieces.count:
                draft.moveJunction(piece, to: point, constrained: constrained)
            case (.curve, .through(let piece, let second)) where pieces.indices.contains(piece):
                draft.moveCurveHandle(piece, second: second, to: point, constrained: constrained)
            default:
                return self
            }
            return draft
        }

        /// Os pontos do traço desta forma; vazio se ela é pequena demais (um clique).
        public func points(arrowHeadLength: Double, spacing: Double = InkShapes.defaultSpacing) -> [BoardPoint] {
            switch kind {
            case .line: InkShapes.line(from: start, to: end)
            case .arrow: InkShapes.arrow(from: start, to: end, headLength: arrowHeadLength)
            case .rectangle: InkShapes.rectangle(from: start, to: end)
            case .ellipse: InkShapes.ellipse(from: start, to: end, spacing: spacing)
            case .curve:
                InkShapes.curve(
                    through: pieces.indices.map { piece in
                        (
                            start: junction(piece), first: pieces[piece].through.0, second: pieces[piece].through.1,
                            end: junction(piece + 1)
                        )
                    }, spacing: spacing)
            }
        }

        /// A curva com um trecho novo no fim (Return), na mesma forma: reto, com as alças a ⅓ e a ⅔ e nenhuma presa, começando
        /// exatamente na ponta final e na direção em que a curva chega a ela (a tangente do fim do último trecho; sem tangente, a
        /// corda dele; sem corda, para a direita). O comprimento é o da corda do último trecho, com `minimumLength` de mínimo para
        /// as alças novas darem para pegar. A ponta nova nasce dentro de `limits` e, com a ponta final à vista (dentro de
        /// `visible`, a área cheia), dentro de `fitting` (a área à vista menos margens e barras por cima do mural): o trecho
        /// encurta para não passar da borda e, sem espaço nem para o mínimo (a curva chegando de frente para a
        /// borda), gira de 45° em 45° até caber, porque um trecho sem tamanho deixaria a ponta nova embaixo das alças dele, sem
        /// como pegá-la. Com a ponta final fora da vista (o mural rolou), o trecho segue a direção sem o recorte da vista.
        /// - Returns: `nil` fora da curva, no teto de trechos (`maximumCurvePieces`), com valor não finito ou sem lugar para um
        ///   trecho do tamanho mínimo de uma forma.
        public func continued(minimumLength: Double, visible: BoardRect?, fitting: BoardRect? = nil, limits: BoardRect) -> Draft? {
            guard kind == .curve, let last = pieces.indices.last, pieces.count < InkShapes.maximumCurvePieces,
                minimumLength.isFinite, InkShapes.isFinite(limits), !limits.isEmpty
            else { return nil }
            let from = junction(last)
            let (_, control2) = InkShapes.cubicControls(
                from: from, through: pieces[last].through.0, pieces[last].through.1, to: end)
            let tangent =
                InkShapes.direction(from: control2, to: end) ?? InkShapes.direction(from: from, to: end) ?? BoardPoint(x: 1, y: 0)
            var heading = tangent
            var length = max(InkShapes.distance(from, end), minimumLength)
            var bounds = limits
            if let visible, InkShapes.isFinite(visible), let seen = InkShapes.overlap(visible, limits),
                (seen.minX...seen.maxX).contains(end.x), (seen.minY...seen.maxY).contains(end.y)
            {
                // A ponta final na faixa da margem ainda está à vista: o encaixe é na área reduzida, e o cálculo de espaço parte
                // de uma área que a inclui, senão o espaço dela seria zero em qualquer direção.
                let target = fitting.flatMap { InkShapes.isFinite($0) ? InkShapes.overlap($0, seen) : nil } ?? seen
                let reach = BoardRect(
                    x: min(target.minX, end.x), y: min(target.minY, end.y),
                    width: max(target.maxX, end.x) - min(target.minX, end.x),
                    height: max(target.maxY, end.y) - min(target.minY, end.y))
                (heading, length) = InkShapes.fitted(from: end, along: tangent, length: length, minimum: minimumLength, in: reach)
                bounds = target
            }
            // Presa à área, a ponta nova que encostou na borda continua dentro dela para o próximo Return.
            let tip = BoardPoint(
                x: min(max(end.x + heading.x * length, bounds.minX), bounds.maxX),
                y: min(max(end.y + heading.y * length, bounds.minY), bounds.maxY))
            guard InkShapes.distance(end, tip) >= InkShapes.minimumExtent else { return nil }
            var draft = self
            draft.joints.append(end)
            draft.end = tip
            draft.pieces.append(CurvePiece(through: (end, end), touched: (false, false)))
            draft.settle(last + 1)
            return draft
        }

        /// A junção `index` (0 é o começo da curva, o número de trechos é o fim) levada até `point`. Os trechos que se encontram
        /// nela a acompanham como uma ponta movida: as alças presas vão pela semelhança da corda velha com a nova (`similarity`),
        /// as soltas acompanham a curva, que já vem junto. Com Shift a junção anda em 45° a partir da anterior, que fica parada; o
        /// começo, que não tem anterior, a partir da seguinte (numa curva de um trecho, cada ponta a partir da outra).
        private mutating func moveJunction(_ index: Int, to point: BoardPoint, constrained: Bool) {
            let anchor = junction(index == 0 ? 1 : index - 1)
            let target = constrained ? InkShapes.snappedEnd(from: anchor, to: point) : point
            let around = [index - 1, index].filter { pieces.indices.contains($0) }
            for piece in around {
                let chord = (junction(piece), junction(piece + 1))
                let follow = InkShapes.similarity(from: chord, to: piece == index ? (target, chord.1) : (chord.0, target))
                if pieces[piece].touched.0 { pieces[piece].through.0 = follow(pieces[piece].through.0) }
                if pieces[piece].touched.1 { pieces[piece].through.1 = follow(pieces[piece].through.1) }
            }
            setJunction(index, target)
            for piece in around { settle(piece) }
        }

        /// A alça arrastada fica presa onde o ponteiro a deixou. Com Shift as duas do trecho vão para o arco simétrico na altura
        /// do ponteiro, e as duas ficam presas: soltar o Shift no meio do arrasto não faz a outra pular.
        private mutating func moveCurveHandle(_ piece: Int, second: Bool, to point: BoardPoint, constrained: Bool) {
            if constrained, let arch = InkShapes.symmetricArch(from: junction(piece), to: junction(piece + 1), height: point) {
                pieces[piece].through = arch
                pieces[piece].touched = (true, true)
            } else if second {
                pieces[piece].through.1 = point
                pieces[piece].touched.1 = true
            } else {
                pieces[piece].through.0 = point
                pieces[piece].touched.0 = true
            }
            settle(piece)
        }

        /// Põe a alça ainda não arrastada do trecho sobre a curva que as outras desenham. Sem nenhuma arrastada, o trecho é a reta.
        private mutating func settle(_ piece: Int) {
            let from = junction(piece)
            let to = junction(piece + 1)
            let current = pieces[piece].through
            switch pieces[piece].touched {
            case (false, false):
                pieces[piece].through = (InkShapes.lerp(from, to, 1.0 / 3), InkShapes.lerp(from, to, 2.0 / 3))
            case (true, false):
                pieces[piece].through.1 = InkShapes.followingHandle(from: from, to: to, pinned: current.0)
            case (false, true):
                pieces[piece].through.0 = InkShapes.followingHandle(from: to, to: from, pinned: current.1)
            case (true, true):
                break
            }
        }
    }

    /// A semelhança (giro, escala e deslocamento) que leva a corda `old` à corda `new`: o que estava preso à corda velha vai
    /// junto, sem mudar de desenho. Uma corda velha mais curta que meio tamanho mínimo não tem direção confiável (a escala
    /// mandaria as alças para longe): aí as alças só acompanham o meio da corda.
    static func similarity(
        from old: (BoardPoint, BoardPoint), to new: (BoardPoint, BoardPoint)
    ) -> (BoardPoint) -> BoardPoint {
        let dx = old.1.x - old.0.x
        let dy = old.1.y - old.0.y
        let length2 = dx * dx + dy * dy
        guard length2 >= (minimumExtent / 2) * (minimumExtent / 2) else {
            let shiftX = (new.0.x + new.1.x - old.0.x - old.1.x) / 2
            let shiftY = (new.0.y + new.1.y - old.0.y - old.1.y) / 2
            return { BoardPoint(x: $0.x + shiftX, y: $0.y + shiftY) }
        }
        let ex = new.1.x - new.0.x
        let ey = new.1.y - new.0.y
        // A corda nova dividida pela velha, como números complexos: o giro e a escala de uma só vez.
        let cosine = (ex * dx + ey * dy) / length2
        let sine = (ey * dx - ex * dy) / length2
        return { point in
            let vx = point.x - old.0.x
            let vy = point.y - old.0.y
            return BoardPoint(x: new.0.x + cosine * vx - sine * vy, y: new.0.y + sine * vx + cosine * vy)
        }
    }

    /// O arco simétrico do Shift: as duas alças a ⅓ e a ⅔ da corda, na altura de `point` sobre ela. `nil` com a corda curta
    /// demais para ter direção.
    static func symmetricArch(
        from start: BoardPoint, to end: BoardPoint, height point: BoardPoint
    ) -> (BoardPoint, BoardPoint)? {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length >= minimumExtent / 2 else { return nil }
        let normalX = -dy / length
        let normalY = dx / length
        let height = (point.x - start.x) * normalX + (point.y - start.y) * normalY
        func onArch(_ t: Double) -> BoardPoint {
            BoardPoint(x: start.x + t * dx + height * normalX, y: start.y + t * dy + height * normalY)
        }
        return (onArch(1.0 / 3), onArch(2.0 / 3))
    }

    // MARK: Curva continuada

    /// A direção de `from` a `to`, com comprimento 1; `nil` com os dois juntos demais para ter direção.
    static func direction(from: BoardPoint, to: BoardPoint) -> BoardPoint? {
        let length = distance(from, to)
        guard length.isFinite, length > 1e-6 else { return nil }
        return BoardPoint(x: (to.x - from.x) / length, y: (to.y - from.y) / length)
    }

    /// O trecho que cabe em `area` a partir de `point`, que está nela: na direção `heading` (de comprimento 1), encurtado até a
    /// borda; sem espaço nem para `minimum` nela, a direção mais perto que tenha, girando de 45° em 45° (primeiro para um lado,
    /// depois para o outro, até a volta); sem nenhuma, a de mais espaço.
    static func fitted(
        from point: BoardPoint, along heading: BoardPoint, length: Double, minimum: Double, in area: BoardRect
    ) -> (heading: BoardPoint, length: Double) {
        // Cosseno e seno dos giros, exatos: um zero que viesse de cos(90°) como 6e-17 tiraria o espaço de quem anda rente à borda.
        let half = 0.5.squareRoot()
        let turns = [(1.0, 0.0), (half, half), (half, -half), (0, 1), (0, -1), (-half, half), (-half, -half), (-1, 0)]
        var widest = (heading: heading, room: 0.0)
        for (cosine, sine) in turns {
            let candidate = BoardPoint(
                x: heading.x * cosine - heading.y * sine, y: heading.x * sine + heading.y * cosine)
            let room = room(from: point, along: candidate, in: area)
            if room >= minimum { return (candidate, min(length, room)) }
            if room > widest.room { widest = (candidate, room) }
        }
        return (widest.heading, min(length, widest.room))
    }

    /// Quanto dá para andar de `point` na direção `heading` (de comprimento 1) sem sair de `area`.
    private static func room(from point: BoardPoint, along heading: BoardPoint, in area: BoardRect) -> Double {
        func axis(_ position: Double, _ step: Double, _ lower: Double, _ upper: Double) -> Double {
            step > 0 ? (upper - position) / step : step < 0 ? (lower - position) / step : .infinity
        }
        return max(0, min(axis(point.x, heading.x, area.minX, area.maxX), axis(point.y, heading.y, area.minY, area.maxY)))
    }

    /// A parte comum dos dois retângulos; `nil` se eles não se cruzam (ou só encostam).
    static func overlap(_ a: BoardRect, _ b: BoardRect) -> BoardRect? {
        let minX = max(a.minX, b.minX)
        let minY = max(a.minY, b.minY)
        let common = BoardRect(x: minX, y: minY, width: min(a.maxX, b.maxX) - minX, height: min(a.maxY, b.maxY) - minY)
        return common.isEmpty ? nil : common
    }

    static func isFinite(_ rect: BoardRect) -> Bool {
        rect.x.isFinite && rect.y.isFinite && rect.width.isFinite && rect.height.isFinite
    }
}

extension InkShapes.Draft: Equatable {
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.kind == rhs.kind && lhs.start == rhs.start && lhs.end == rhs.end && lhs.joints == rhs.joints
            && lhs.pieces == rhs.pieces
    }
}
