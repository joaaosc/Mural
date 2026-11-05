import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Geometria das ligações no mural")
struct ConnectorGeometryTests {
    private static let tolerance: CGFloat = 0.000_1

    private func expectClose(
        _ point: CGPoint?, _ expected: CGPoint, sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard let point else {
            Issue.record("sem ponto", sourceLocation: sourceLocation)
            return
        }
        #expect(abs(point.x - expected.x) < Self.tolerance, "x \(point.x) ≠ \(expected.x)", sourceLocation: sourceLocation)
        #expect(abs(point.y - expected.y) < Self.tolerance, "y \(point.y) ≠ \(expected.y)", sourceLocation: sourceLocation)
    }

    @Test("A linha vai de centro a centro e para a 4 pt da borda de cada cartão")
    func horizontalSegment() throws {
        let segment = try #require(
            ConnectorGeometry.segment(
                from: CGRect(x: 0, y: 0, width: 100, height: 50), to: CGRect(x: 300, y: 0, width: 100, height: 50)))
        expectClose(segment.start, CGPoint(x: 104, y: 25))
        expectClose(segment.end, CGPoint(x: 296, y: 25))
    }

    @Test("Na diagonal a linha sai pelo canto, na mesma reta dos centros, a 4 pt dele")
    func diagonalSegment() throws {
        let segment = try #require(
            ConnectorGeometry.segment(
                from: CGRect(x: 0, y: 0, width: 100, height: 100), to: CGRect(x: 300, y: 300, width: 100, height: 100)))
        let offset = 4 / 2.0.squareRoot()
        expectClose(segment.start, CGPoint(x: 100 + offset, y: 100 + offset))
        expectClose(segment.end, CGPoint(x: 300 - offset, y: 300 - offset))
    }

    @Test("Na vertical, com cartões de tamanhos diferentes, cada ponta respeita o próprio cartão")
    func verticalSegmentWithDifferentSizes() throws {
        let segment = try #require(
            ConnectorGeometry.segment(
                from: CGRect(x: 0, y: 400, width: 200, height: 40), to: CGRect(x: 80, y: 0, width: 40, height: 300)))
        expectClose(segment.start, CGPoint(x: 100, y: 396))
        expectClose(segment.end, CGPoint(x: 100, y: 304))
    }

    @Test("Cartões que se tocam, se sobrepõem ou estão perto demais para as folgas não têm linha")
    func noSegmentWithoutRoom() {
        let card = CGRect(x: 0, y: 0, width: 100, height: 50)
        #expect(ConnectorGeometry.segment(from: card, to: CGRect(x: 100, y: 0, width: 100, height: 50)) == nil, "borda com borda")
        #expect(ConnectorGeometry.segment(from: card, to: CGRect(x: 50, y: 20, width: 100, height: 50)) == nil, "sobrepostos")
        #expect(ConnectorGeometry.segment(from: card, to: card) == nil, "o mesmo quadro")
        #expect(ConnectorGeometry.segment(from: card, to: CGRect(x: 107, y: 0, width: 100, height: 50)) == nil, "7 pt < 2 × 4 pt")
        #expect(ConnectorGeometry.segment(from: card, to: CGRect(x: 109, y: 0, width: 100, height: 50)) != nil, "9 pt cabe")
    }

    @Test("A ponta de seta tem 12 pt de comprimento e 30° de abertura, com o bico na ponta da linha")
    func arrowheadShape() {
        let triangle = ConnectorGeometry.arrowhead(tip: CGPoint(x: 100, y: 0), from: CGPoint(x: 0, y: 0))
        #expect(triangle.count == 3)
        let halfBase = 12 * tan(CGFloat.pi / 12)
        expectClose(triangle.first, CGPoint(x: 100, y: 0))
        expectClose(triangle.dropFirst().first, CGPoint(x: 88, y: halfBase))
        expectClose(triangle.last, CGPoint(x: 88, y: -halfBase))
        // A abertura medida no bico, entre os dois lados do triângulo.
        let left = atan2(triangle[1].y - triangle[0].y, triangle[1].x - triangle[0].x)
        let right = atan2(triangle[2].y - triangle[0].y, triangle[2].x - triangle[0].x)
        let opening = 2 * CGFloat.pi - abs(left - right)
        #expect(abs(opening - CGFloat.pi / 6) < Self.tolerance)
    }

    @Test("Sem ponta não há seta, no fim há uma no fim e nas duas há uma em cada ponta, apontando para fora")
    func arrowheadsPerHead() {
        let segment = ConnectorGeometry.Segment(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 100))
        #expect(ConnectorGeometry.arrowheads(for: segment, head: BoardConnector.Head.none).isEmpty)
        let end = ConnectorGeometry.arrowheads(for: segment, head: .end)
        #expect(end.count == 1)
        expectClose(end.first?.first, segment.end)
        let both = ConnectorGeometry.arrowheads(for: segment, head: .both)
        #expect(both.count == 2)
        expectClose(both.first?.first, segment.end)
        expectClose(both.last?.first, segment.start)
        expectClose(both.last?.dropFirst().first, CGPoint(x: 12 * tan(CGFloat.pi / 12), y: 12))
    }

    @Test("O traço termina na base da seta, para não passar do bico; sem seta fica inteiro")
    func shaftStopsAtTheArrowheads() {
        let segment = ConnectorGeometry.Segment(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 0))
        #expect(ConnectorGeometry.shaft(for: segment, head: BoardConnector.Head.none) == segment)
        expectClose(ConnectorGeometry.shaft(for: segment, head: .end).end, CGPoint(x: 88, y: 0))
        expectClose(ConnectorGeometry.shaft(for: segment, head: .end).start, CGPoint(x: 0, y: 0))
        let both = ConnectorGeometry.shaft(for: segment, head: .both)
        expectClose(both.start, CGPoint(x: 12, y: 0))
        expectClose(both.end, CGPoint(x: 88, y: 0))
        let short = ConnectorGeometry.Segment(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 20, y: 0))
        #expect(ConnectorGeometry.shaft(for: short, head: .both) == short, "curta demais para duas setas")
    }

    @Test("A distância até a linha é a do ponto mais perto dela, inclusive além das pontas")
    func distanceToSegment() {
        let segment = ConnectorGeometry.Segment(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 0))
        #expect(abs(ConnectorGeometry.distance(from: CGPoint(x: 50, y: 6), to: segment) - 6) < Self.tolerance)
        #expect(abs(ConnectorGeometry.distance(from: CGPoint(x: -3, y: 4), to: segment) - 5) < Self.tolerance)
        #expect(abs(ConnectorGeometry.distance(from: CGPoint(x: 103, y: -4), to: segment) - 5) < Self.tolerance)
        #expect(ConnectorGeometry.distance(from: CGPoint(x: 30, y: 0), to: segment) < Self.tolerance)
        let point = ConnectorGeometry.Segment(start: CGPoint(x: 1, y: 1), end: CGPoint(x: 1, y: 1))
        #expect(abs(ConnectorGeometry.distance(from: CGPoint(x: 4, y: 5), to: point) - 5) < Self.tolerance)
    }

    @Test("Sozinha, a ligação fica no eixo dos centros; com a contrária, cada uma sai 5 pt para a direita do próprio sentido")
    func oppositeDirectionsRunParallel() throws {
        let a = BoardItem(kind: .text, title: "A")
        let b = BoardItem(kind: .text, title: "B")
        let frames = [a.id: CGRect(x: 0, y: 0, width: 100, height: 50), b.id: CGRect(x: 300, y: 0, width: 100, height: 50)]
        let forward = BoardConnector(from: a.id, to: b.id)
        let back = BoardConnector(from: b.id, to: a.id)
        func lines(_ connectors: [BoardConnector]) -> [ConnectorGeometry.Line] {
            let resolved = connectors.map { ConnectorGeometry.Resolved(connector: $0, from: $0.from, to: $0.to) }
            return ConnectorGeometry.lines(for: resolved) { frames[$0] }
        }

        let alone = try #require(lines([forward]).first)
        expectClose(alone.segment.start, CGPoint(x: 104, y: 25))
        expectClose(alone.segment.end, CGPoint(x: 296, y: 25))

        let pair = lines([forward, back])
        let ida = try #require(pair.first { $0.id == forward.id })
        let volta = try #require(pair.first { $0.id == back.id })
        // Na tela (y para baixo), a direita de quem vai para o leste é o sul, e a de quem volta é o norte.
        expectClose(ida.segment.start, CGPoint(x: 104, y: 30))
        expectClose(ida.segment.end, CGPoint(x: 296, y: 30))
        expectClose(volta.segment.start, CGPoint(x: 296, y: 20))
        expectClose(volta.segment.end, CGPoint(x: 104, y: 20))

        // Toque: o ponto sobre uma linha está a 10 pt da outra, então só a certa fica dentro da área de clique.
        let onForward = CGPoint(x: 200, y: 30)
        #expect(ConnectorGeometry.distance(from: onForward, to: ida.segment) < Self.tolerance)
        #expect(ConnectorGeometry.distance(from: onForward, to: volta.segment) >= ConnectorHitTarget.hitWidth - Self.tolerance)
    }

    /// Confere um par A→B e B→A: nenhuma ponta dentro de um quadro, cada uma a 4 pt (ao longo da linha) da borda do cartão para
    /// onde aponta o seu lado, e as duas linhas paralelas, 10 pt uma da outra.
    private func expectParallelPair(_ a: CGRect, _ b: CGRect, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let ida = BoardItem(kind: .text, title: "A")
        let volta = BoardItem(kind: .text, title: "B")
        let frames = [ida.id: a, volta.id: b]
        let resolved = [
            ConnectorGeometry.Resolved(connector: BoardConnector(from: ida.id, to: volta.id), from: ida.id, to: volta.id),
            ConnectorGeometry.Resolved(connector: BoardConnector(from: volta.id, to: ida.id), from: volta.id, to: ida.id),
        ]
        let lines = ConnectorGeometry.lines(for: resolved) { frames[$0] }
        #expect(lines.count == 2, sourceLocation: sourceLocation)
        for (line, rects) in zip(lines, [(a, b), (b, a)]) {
            let (origin, target) = rects
            let segment = line.segment
            #expect(
                !origin.contains(segment.start) && !target.contains(segment.end), "ponta dentro do quadro", sourceLocation: sourceLocation)
            let length = segment.length
            let unit = CGPoint(x: (segment.end.x - segment.start.x) / length, y: (segment.end.y - segment.start.y) / length)
            // Voltando 4 pt ao longo da linha a partir de cada ponta, cai-se exatamente na borda do quadro.
            let back = CGPoint(x: segment.start.x - unit.x * 4, y: segment.start.y - unit.y * 4)
            let forward = CGPoint(x: segment.end.x + unit.x * 4, y: segment.end.y + unit.y * 4)
            for (point, rect) in [(back, origin), (forward, target)] {
                #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(point), "folga maior que 4 pt", sourceLocation: sourceLocation)
                #expect(!rect.insetBy(dx: 0.01, dy: 0.01).contains(point), "folga menor que 4 pt", sourceLocation: sourceLocation)
            }
        }
        let first = lines[0].segment
        let second = lines[1].segment
        let length = first.length
        let cross =
            (second.start.x - first.start.x) * (first.end.y - first.start.y)
            - (second.start.y - first.start.y) * (first.end.x - first.start.x)
        #expect(abs(abs(cross / length) - 10) < 0.01, "as linhas não estão a 10 pt", sourceLocation: sourceLocation)
        let parallel =
            (second.end.x - second.start.x) * (first.end.y - first.start.y)
            - (second.end.y - second.start.y) * (first.end.x - first.start.x)
        #expect(abs(parallel) < 0.01 * length * second.length / 100, "linhas não paralelas", sourceLocation: sourceLocation)
    }

    @Test("O par fica a 4 pt da borda e a 10 pt entre si na diagonal, com cartão largo, quase paralelo à borda e com cartões próximos")
    func parallelPairKeepsTheGapInAnyAngle() throws {
        // Diagonal.
        try expectParallelPair(CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 300, y: 300, width: 100, height: 100))
        // Cartão largo (300×60) com o outro acima e à direita: a linha é quase paralela à borda de cima.
        try expectParallelPair(CGRect(x: 0, y: 200, width: 300, height: 60), CGRect(x: 400, y: 0, width: 80, height: 80))
        // Quase paralela à borda: ângulo de ~80° com a normal da borda cruzada.
        try expectParallelPair(CGRect(x: 0, y: 0, width: 400, height: 40), CGRect(x: 500, y: 60, width: 400, height: 40))
        // Cartões muito próximos: 10 pt entre as bordas, só 2 pt de linha depois das duas folgas.
        try expectParallelPair(CGRect(x: 0, y: 0, width: 100, height: 50), CGRect(x: 110, y: 0, width: 100, height: 50))
        // Cartões tão próximos que não cabe linha nenhuma: sem espaço, nenhuma das duas é desenhada.
        let a = BoardItem(kind: .text, title: "A")
        let b = BoardItem(kind: .text, title: "B")
        let frames = [a.id: CGRect(x: 0, y: 0, width: 100, height: 50), b.id: CGRect(x: 107, y: 0, width: 100, height: 50)]
        let tight = [
            ConnectorGeometry.Resolved(connector: BoardConnector(from: a.id, to: b.id), from: a.id, to: b.id),
            ConnectorGeometry.Resolved(connector: BoardConnector(from: b.id, to: a.id), from: b.id, to: a.id),
        ]
        #expect(ConnectorGeometry.lines(for: tight) { frames[$0] }.isEmpty)
    }

    @Test("A ponta dentro de pasta vai para a pasta solta que a contém; no mesmo cartão solto a ligação não aparece")
    func endpointsInsideFoldersUseTheRootCard() {
        let note = BoardItem(kind: .text, title: "Nota")
        let folder = BoardItem(kind: .folder, title: "Pasta")
        let subfolder = BoardItem(kind: .folder, title: "Subpasta", parentID: folder.id)
        let deep = BoardItem(kind: .text, title: "Funda", parentID: subfolder.id)
        let sibling = BoardItem(kind: .text, title: "Vizinha", parentID: folder.id)
        let roots = ConnectorGeometry.rootIDs(of: [deep, note, sibling, subfolder, folder])
        #expect(roots[note.id] == note.id)
        #expect(roots[folder.id] == folder.id)
        #expect(roots[subfolder.id] == folder.id)
        #expect(roots[deep.id] == folder.id)
        #expect(roots[sibling.id] == folder.id)

        let toDeep = BoardConnector(from: note.id, to: deep.id)
        let inside = BoardConnector(from: deep.id, to: sibling.id)
        let dangling = BoardConnector(from: note.id, to: UUID())
        let resolved = ConnectorGeometry.resolve([toDeep, inside, dangling], rootIDs: roots)
        #expect(resolved == [ConnectorGeometry.Resolved(connector: toDeep, from: note.id, to: folder.id)])

        let frames = [note.id: CGRect(x: 0, y: 0, width: 100, height: 50), folder.id: CGRect(x: 300, y: 0, width: 100, height: 50)]
        let lines = ConnectorGeometry.lines(for: resolved, frame: { frames[$0] })
        #expect(lines.map(\.id) == [toDeep.id])
        expectClose(lines.first?.segment.end, CGPoint(x: 296, y: 25))
        #expect(ConnectorGeometry.lines(for: resolved, frame: { $0 == note.id ? frames[$0] : nil }).isEmpty, "sem quadro, sem linha")
    }

    @Test("Um laço na cadeia de pastas não trava a conta e deixa os cartões dele de fora")
    func folderCycleIsIgnored() {
        let firstID = UUID()
        let secondID = UUID()
        let first = BoardItem(id: firstID, kind: .folder, title: "A", parentID: secondID)
        let second = BoardItem(id: secondID, kind: .folder, title: "B", parentID: firstID)
        let loose = BoardItem(kind: .text, title: "Solta")
        let roots = ConnectorGeometry.rootIDs(of: [first, second, loose])
        #expect(roots == [loose.id: loose.id])
    }
}
