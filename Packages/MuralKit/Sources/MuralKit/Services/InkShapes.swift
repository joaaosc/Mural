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
    /// O maior número de trechos de uma curva: múltiplo de 3 (as alças a ⅓ e a ⅔ caem em pontos guardados) com os `count + 1`
    /// pontos cabendo num traço.
    static let maximumCurveSegments = (InkStroke.maximumPoints - 1) / 3 * 3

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

    /// Curva de Bézier cúbica de `start` a `end` que passa por `first` a ⅓ do caminho e por `second` a ⅔ (as alças da ferramenta
    /// Curva). Com as duas alças a menos de `straightTolerance` da corda, sai a reta. A contagem de trechos é múltipla de 3, para
    /// os pontos a ⅓ e a ⅔ serem pontos guardados, e para no teto de pontos de um traço.
    public static func curve(
        from start: BoardPoint, through first: BoardPoint, _ second: BoardPoint, to end: BoardPoint,
        spacing: Double = defaultSpacing
    ) -> [BoardPoint] {
        guard isFinite(start, first, second, end) else { return [] }
        // Um clique não é curva. Com as pontas juntas a curva é um laço, e ele também precisa do tamanho mínimo.
        let extent = max(distance(start, end), distance(start, first), distance(start, second))
        guard extent >= minimumExtent else { return [] }
        let (control1, control2) = cubicControls(from: start, through: first, second, to: end)
        guard isFinite(control1, control2) else { return [] }
        // A velocidade da cúbica nunca passa de três vezes o maior lado da poligonal de controle: amostrar por essa conta deixa
        // vizinhos a no máximo `spacing`.
        let bound = 3 * max(distance(start, control1), distance(control1, control2), distance(control2, end))
        let wanted = sampleCount(length: bound, spacing: spacing, minimum: 12)
        let count = min((wanted + 2) / 3 * 3, maximumCurveSegments)
        return (0...count).map { index in
            bezier(start, control1, control2, end, at: Double(index) / Double(count))
        }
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
    /// duas para lados opostos faz um S.
    public struct Draft: Sendable {
        /// Uma alça que o arrasto pode mover.
        public enum Handle: Hashable, Sendable {
            /// A ponta onde o desenho começou (linha, seta e curva) ou o canto onde ele começou (retângulo e elipse).
            case start
            /// A ponta onde o desenho terminou, ou o canto oposto ao do começo.
            case end
            /// O canto com o x do começo e o y do fim (retângulo e elipse).
            case startXEndY
            /// O canto com o x do fim e o y do começo (retângulo e elipse).
            case endXStartY
            /// O ponto por onde a curva passa a ⅓ do caminho.
            case firstThrough
            /// O ponto por onde a curva passa a ⅔ do caminho.
            case secondThrough

            /// As alças que ficam sobre a curva (as outras são pontas e cantos).
            public var isCurveHandle: Bool { self == .firstThrough || self == .secondThrough }
        }

        /// Uma alça e onde ela está, em pontos do mural.
        public struct HandlePoint: Hashable, Sendable {
            public let handle: Handle
            public let point: BoardPoint
        }

        public let kind: Kind
        public private(set) var start: BoardPoint
        public private(set) var end: BoardPoint
        /// Os pontos da curva a ⅓ e a ⅔ do caminho; `nil` fora da curva.
        public private(set) var through: (BoardPoint, BoardPoint)?
        /// Quais alças da curva já foram arrastadas: ficam presas onde a pessoa as deixou. A outra acompanha a curva.
        public private(set) var touched: (Bool, Bool)

        /// A forma arrastada de `start` até `point`. Com `constrained` (Shift) a linha, a seta e a corda da curva param em
        /// ângulos de 45°, o retângulo vira quadrado e a elipse, círculo. A curva começa reta, com as alças a ⅓ e a ⅔.
        public init(_ kind: Kind, from start: BoardPoint, to point: BoardPoint, constrained: Bool = false) {
            self.kind = kind
            self.start = start
            switch kind {
            case .line, .arrow, .curve: end = constrained ? InkShapes.snappedEnd(from: start, to: point) : point
            case .rectangle, .ellipse: end = constrained ? InkShapes.squaredCorner(from: start, to: point) : point
            }
            through = kind == .curve ? (start, start) : nil
            touched = (false, false)
            settle()
        }

        /// As alças desta forma, na ordem em que o toque as procura num empate: na curva, as dela antes das pontas.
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
                guard let through else { return [] }
                return [
                    HandlePoint(handle: .firstThrough, point: through.0),
                    HandlePoint(handle: .secondThrough, point: through.1),
                    HandlePoint(handle: .start, point: start), HandlePoint(handle: .end, point: end),
                ]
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

        /// A forma com `handle` levada até `point`. Com `constrained` (Shift) a ponta da linha, da seta e da curva anda em ângulos
        /// de 45° a partir da outra ponta, o canto do retângulo e da elipse faz um quadrado ou um círculo com o canto oposto, e a
        /// alça da curva faz um arco simétrico. Mover uma ponta da curva gira e estica a curva inteira sem mudar o desenho dela.
        /// Uma alça que a forma não tem, ou um ponto não finito, não muda nada.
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
            case (.curve, .start), (.curve, .end):
                draft.moveCurveEnd(handle, to: point, constrained: constrained)
            case (.curve, .firstThrough), (.curve, .secondThrough):
                draft.moveCurveHandle(handle, to: point, constrained: constrained)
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
            case .curve: through.map { InkShapes.curve(from: start, through: $0.0, $0.1, to: end, spacing: spacing) } ?? []
            }
        }

        /// A ponta nova da curva leva as alças presas pela semelhança da corda velha com a nova (`similarity`); as soltas
        /// acompanham a curva, que já vem junto.
        private mutating func moveCurveEnd(_ handle: Handle, to point: BoardPoint, constrained: Bool) {
            let newStart = handle == .start ? (constrained ? InkShapes.snappedEnd(from: end, to: point) : point) : start
            let newEnd = handle == .end ? (constrained ? InkShapes.snappedEnd(from: start, to: point) : point) : end
            if let through {
                let follow = InkShapes.similarity(from: (start, end), to: (newStart, newEnd))
                self.through = (touched.0 ? follow(through.0) : through.0, touched.1 ? follow(through.1) : through.1)
            }
            start = newStart
            end = newEnd
            settle()
        }

        /// A alça arrastada fica presa onde o ponteiro a deixou. Com Shift as duas vão para o arco simétrico na altura do
        /// ponteiro, e as duas ficam presas: soltar o Shift no meio do arrasto não faz a outra pular.
        private mutating func moveCurveHandle(_ handle: Handle, to point: BoardPoint, constrained: Bool) {
            guard var pair = through else { return }
            if constrained, let arch = InkShapes.symmetricArch(from: start, to: end, height: point) {
                pair = arch
                touched = (true, true)
            } else if handle == .firstThrough {
                pair.0 = point
                touched.0 = true
            } else {
                pair.1 = point
                touched.1 = true
            }
            through = pair
            settle()
        }

        /// Põe a alça da curva ainda não arrastada sobre a curva que as outras desenham. Sem nenhuma arrastada, a curva é a reta.
        private mutating func settle() {
            guard let current = through else { return }
            switch touched {
            case (false, false):
                through = (InkShapes.lerp(start, end, 1.0 / 3), InkShapes.lerp(start, end, 2.0 / 3))
            case (true, false):
                through = (current.0, InkShapes.followingHandle(from: start, to: end, pinned: current.0))
            case (false, true):
                through = (InkShapes.followingHandle(from: end, to: start, pinned: current.1), current.1)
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
}

extension InkShapes.Draft: Equatable {
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.kind == rhs.kind && lhs.start == rhs.start && lhs.end == rhs.end && lhs.touched == rhs.touched
            && lhs.through?.0 == rhs.through?.0 && lhs.through?.1 == rhs.through?.1
    }
}
