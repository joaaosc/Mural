import CoreGraphics
import Foundation
import MuralKit

/// A geometria das ligações no mural, sem nada de tela: de que cartão solto até qual a linha vai, onde ela começa e termina, as
/// pontas de seta e a distância de um ponto até ela. Tudo em pontos do mural, os mesmos dos quadros dos cartões.
///
/// A conta é separada em duas partes porque elas mudam em ritmos diferentes. Achar o cartão solto de cada ponta
/// (`resolve(_:rootIDs:)`) só muda quando o conteúdo do mural muda; cortar a linha na borda dos quadros (`lines(for:frame:)`)
/// muda a cada quadro de um arrasto, e por isso só faz contas com retângulos já prontos.
nonisolated enum ConnectorGeometry {
    /// O espaço entre a ponta da linha e a borda do cartão: a seta encosta no cartão sem entrar nele.
    static let gap: CGFloat = 4
    /// O comprimento da ponta de seta, da ponta até o meio da base.
    static let headLength: CGFloat = 12
    /// O quanto cada linha sai do eixo dos centros quando as duas direções existem entre os mesmos cartões, em pontos do mural: as
    /// duas ficam 10 pt uma da outra, a largura da área de clique (`ConnectorHitTarget.hitWidth`), então as áreas se encostam sem se
    /// sobrepor e cada clique acerta só a sua linha. Em pontos do mural, como o resto: o par se aproxima junto com o zoom.
    static let parallelOffset: CGFloat = 5
    /// A abertura da ponta de seta: 30°, metade para cada lado da linha.
    static let headAngle: CGFloat = .pi / 6

    /// Um trecho reto do mural.
    struct Segment: Equatable, Sendable {
        var start: CGPoint
        var end: CGPoint

        var length: CGFloat { hypot(end.x - start.x, end.y - start.y) }

        /// O mesmo trecho deslocado `distance` para a direita de quem anda de `start` a `end` (na tela, com o y para baixo).
        func shiftedRight(by distance: CGFloat) -> Segment {
            let length = length
            guard length > 0 else { return self }
            let shift = CGPoint(x: -(end.y - start.y) / length * distance, y: (end.x - start.x) / length * distance)
            return Segment(
                start: CGPoint(x: start.x + shift.x, y: start.y + shift.y), end: CGPoint(x: end.x + shift.x, y: end.y + shift.y))
        }

        /// O menor retângulo que contém o trecho (sem largura numa linha reta na horizontal ou na vertical).
        var bounds: CGRect {
            CGRect(
                x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        }
    }

    /// Uma ligação com as pontas já trocadas pelos cartões soltos onde ela aparece.
    struct Resolved: Equatable, Sendable {
        let connector: BoardConnector
        /// O cartão solto de onde a linha sai: o próprio `connector.from`, ou a pasta solta que o contém.
        let from: UUID
        /// O cartão solto aonde a linha chega.
        let to: UUID
    }

    /// Uma ligação pronta para desenhar.
    struct Line: Equatable, Identifiable, Sendable {
        let connector: BoardConnector
        let segment: Segment

        var id: UUID { connector.id }
    }

    // MARK: Cartões soltos

    /// Para cada cartão do mural, o cartão solto que o contém: ele mesmo quando já está solto, senão a pasta da raiz onde ele está
    /// guardado (o ancestral sem `parentID`). Um laço na cadeia de pastas, que o conserto da estrutura não deixa existir, não
    /// trava a conta: o cartão fica de fora.
    static func rootIDs(of items: [BoardItem]) -> [UUID: UUID] {
        var parents: [UUID: UUID?] = [:]
        parents.reserveCapacity(items.count)
        for item in items where parents[item.id] == nil { parents[item.id] = item.parentID }
        var roots: [UUID: UUID] = [:]
        roots.reserveCapacity(parents.count)
        for id in parents.keys where roots[id] == nil {
            // Sobe até o cartão solto, guardando o caminho para que todos os cartões dele recebam a mesma resposta de uma vez.
            var chain: [UUID] = []
            var current = id
            var root: UUID?
            while chain.count <= parents.count {
                if let known = roots[current] {
                    root = known
                    break
                }
                guard let parent = parents[current] else { break }
                chain.append(current)
                guard let parent else {
                    root = current
                    break
                }
                current = parent
            }
            guard let root else { continue }
            for member in chain { roots[member] = root }
        }
        return roots
    }

    /// As ligações que aparecem no mural, com as pontas nos cartões soltos. Some a ligação com uma ponta que não é cartão do
    /// mural e a que liga dois cartões guardados no mesmo cartão solto (as duas pontas cairiam no mesmo quadro).
    static func resolve(_ connectors: [BoardConnector], rootIDs: [UUID: UUID]) -> [Resolved] {
        connectors.compactMap { connector in
            guard let from = rootIDs[connector.from], let to = rootIDs[connector.to], from != to else { return nil }
            return Resolved(connector: connector, from: from, to: to)
        }
    }

    // MARK: Linhas

    /// As linhas das ligações com os quadros de agora (`frame` devolve o quadro de um cartão solto, em pontos do mural, ou `nil`
    /// quando ele não está na tela). Ficam de fora as ligações sem quadro numa ponta e as de cartões que se tocam.
    ///
    /// Quando existem A→B e B→A (depois de trocar as pontas pelos cartões soltos), cada linha é deslocada `parallelOffset` para a
    /// direita do próprio sentido, então as duas ficam paralelas, as setas não se sobrepõem e cada uma tem a sua área de clique. O
    /// deslocamento vem depois do corte na borda: as pontas continuam a `gap` da borda (a menos de 3,6 pt, no pior ângulo). Uma
    /// ligação sem a contrária fica exatamente no eixo dos centros.
    static func lines(for connectors: [Resolved], frame: (UUID) -> CGRect?) -> [Line] {
        var directions = Set<[UUID]>()
        for resolved in connectors { directions.insert([resolved.from, resolved.to]) }
        return connectors.compactMap { resolved in
            guard let start = frame(resolved.from), let end = frame(resolved.to),
                var segment = segment(from: start, to: end)
            else { return nil }
            if directions.contains([resolved.to, resolved.from]) { segment = segment.shiftedRight(by: parallelOffset) }
            return Line(connector: resolved.connector, segment: segment)
        }
    }

    /// O trecho do centro de `first` ao centro de `second`, cortado na borda de cada quadro e afastado dela por `gap`.
    /// - Returns: `nil` quando os quadros se tocam ou se sobrepõem (não há espaço entre eles para a linha) ou quando a folga
    ///   das duas pontas já ocupa todo o espaço entre eles.
    static func segment(from first: CGRect, to second: CGRect) -> Segment? {
        let first = first.standardized
        let second = second.standardized
        let touching =
            first.minX <= second.maxX && second.minX <= first.maxX && first.minY <= second.maxY && second.minY <= first.maxY
        guard !touching else { return nil }
        let startCenter = CGPoint(x: first.midX, y: first.midY)
        let endCenter = CGPoint(x: second.midX, y: second.midY)
        let dx = endCenter.x - startCenter.x
        let dy = endCenter.y - startCenter.y
        let distance = hypot(dx, dy)
        guard distance > 0 else { return nil }
        // Que fração do caminho entre os centros fica dentro de cada quadro: a linha sai pela primeira borda que cruza.
        let exit = borderFraction(halfWidth: first.width / 2, halfHeight: first.height / 2, dx: dx, dy: dy)
        let entry = borderFraction(halfWidth: second.width / 2, halfHeight: second.height / 2, dx: dx, dy: dy)
        let startFraction = exit + gap / distance
        let endFraction = 1 - entry - gap / distance
        guard endFraction > startFraction else { return nil }
        return Segment(
            start: CGPoint(x: startCenter.x + dx * startFraction, y: startCenter.y + dy * startFraction),
            end: CGPoint(x: startCenter.x + dx * endFraction, y: startCenter.y + dy * endFraction))
    }

    /// A fração de (`dx`, `dy`) que, saindo do centro de um retângulo com estas meias medidas, chega à borda dele.
    private static func borderFraction(halfWidth: CGFloat, halfHeight: CGFloat, dx: CGFloat, dy: CGFloat) -> CGFloat {
        let horizontal = dx == 0 ? CGFloat.infinity : halfWidth / abs(dx)
        let vertical = dy == 0 ? CGFloat.infinity : halfHeight / abs(dy)
        return min(horizontal, vertical)
    }

    // MARK: Pontas de seta

    /// Os triângulos das pontas de seta: um no fim com `.end`, um em cada ponta com `.both`, nenhum com `.none`. Cada triângulo
    /// vem como três pontos, o primeiro na ponta da linha.
    static func arrowheads(for segment: Segment, head: BoardConnector.Head) -> [[CGPoint]] {
        switch head {
        case .none: []
        case .end: [arrowhead(tip: segment.end, from: segment.start)]
        case .both: [arrowhead(tip: segment.end, from: segment.start), arrowhead(tip: segment.start, from: segment.end)]
        }
    }

    /// O triângulo da seta com a ponta em `tip`, apontando na direção de `from` para `tip`.
    static func arrowhead(tip: CGPoint, from tail: CGPoint) -> [CGPoint] {
        let length = hypot(tip.x - tail.x, tip.y - tail.y)
        guard length > 0 else { return [tip, tip, tip] }
        let unit = CGPoint(x: (tip.x - tail.x) / length, y: (tip.y - tail.y) / length)
        let base = CGPoint(x: tip.x - unit.x * headLength, y: tip.y - unit.y * headLength)
        let halfBase = headLength * tan(headAngle / 2)
        // A perpendicular à linha, para abrir a base para os dois lados.
        let normal = CGPoint(x: -unit.y * halfBase, y: unit.x * halfBase)
        return [tip, CGPoint(x: base.x + normal.x, y: base.y + normal.y), CGPoint(x: base.x - normal.x, y: base.y - normal.y)]
    }

    /// O trecho que o traço da linha ocupa: termina na base de cada ponta de seta, para a ponta do traço não aparecer além do
    /// bico do triângulo. Uma linha curta demais para as setas fica como está.
    static func shaft(for segment: Segment, head: BoardConnector.Head) -> Segment {
        let length = segment.length
        let trimmedEnds: CGFloat = head == .both ? 2 : (head == .end ? 1 : 0)
        guard trimmedEnds > 0, length > headLength * trimmedEnds else { return segment }
        let ux = (segment.end.x - segment.start.x) / length
        let uy = (segment.end.y - segment.start.y) / length
        var shaft = segment
        shaft.end = CGPoint(x: segment.end.x - ux * headLength, y: segment.end.y - uy * headLength)
        if head == .both {
            shaft.start = CGPoint(x: segment.start.x + ux * headLength, y: segment.start.y + uy * headLength)
        }
        return shaft
    }

    // MARK: Clique

    /// A menor distância de `point` a algum ponto do trecho (não da reta inteira): perto de uma ponta, vale a distância até ela.
    static func distance(from point: CGPoint, to segment: Segment) -> CGFloat {
        let dx = segment.end.x - segment.start.x
        let dy = segment.end.y - segment.start.y
        let squaredLength = dx * dx + dy * dy
        guard squaredLength > 0 else { return hypot(point.x - segment.start.x, point.y - segment.start.y) }
        let projection = ((point.x - segment.start.x) * dx + (point.y - segment.start.y) * dy) / squaredLength
        let clamped = min(max(projection, 0), 1)
        let closest = CGPoint(x: segment.start.x + dx * clamped, y: segment.start.y + dy * clamped)
        return hypot(point.x - closest.x, point.y - closest.y)
    }
}
