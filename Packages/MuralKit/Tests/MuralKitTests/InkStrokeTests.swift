import Foundation
import Testing

@testable import MuralKit

@Suite("Traços de tinta no mural")
struct InkStrokeTests {
    private static let date = Date(timeIntervalSinceReferenceDate: 800_000_000.25)

    private static func id(_ number: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-4000-8000-%012lX", number))!
    }

    private static func stroke(
        _ number: Int = 100, points: [BoardPoint] = [BoardPoint(x: 10, y: 20), BoardPoint(x: 30.5, y: 40)],
        width: Double = 2, tool: InkTool = .pen
    ) -> InkStroke {
        InkStroke(id: id(number), points: points, width: width, color: .black, tool: tool, createdAt: date)
    }

    /// O mesmo codificador do `board.json` do repositório: chaves em ordem e datas em segundos desde 2001.
    private static func repositoryJSON<Value: Encodable>(_ value: Value) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSinceReferenceDate)
        }
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private static func decodeRepositoryJSON<Value: Decodable>(_ type: Value.Type, from text: String) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            Date(timeIntervalSinceReferenceDate: try decoder.singleValueContainer().decode(Double.self))
        }
        return try decoder.decode(type, from: Data(text.utf8))
    }

    /// Um mural da versão 14 sem tinta, com pasta, post-its, cor, tamanho, contato e texto livre, montado sempre igual.
    private static func legacyBoard() -> Board {
        let folder = BoardItem(id: id(1), kind: .folder, title: "Pasta", createdAt: date, position: BoardPoint(x: 40, y: 60))
        let sticky = BoardItem(
            id: id(2), kind: .sticky, title: "Post-it", createdAt: date.addingTimeInterval(1), parentID: folder.id,
            text: "Post-it", stickyColor: .yellow)
        let note = BoardItem(
            id: id(3), kind: .text, title: "Nota", createdAt: date.addingTimeInterval(2), position: BoardPoint(x: 300.5, y: 120),
            text: "Texto da nota", colorTag: .blue)
        let loose = BoardItem(
            id: id(4), kind: .sticky, title: "Solto", createdAt: date.addingTimeInterval(3), position: BoardPoint(x: 600, y: 40),
            text: "Solto", stickyColor: .pink, size: BoardSize(width: 200, height: 160))
        let contact = BoardItem(
            id: id(5), kind: .contact, title: "Fulana", createdAt: date.addingTimeInterval(4), position: BoardPoint(x: 900, y: 300),
            contact: ContactSnapshot(givenName: "Fulana", familyName: "de Tal", emails: [LabeledValue(label: "casa", value: "f@x.test")]))
        let free = BoardFreeText(
            id: id(6), text: "Anotação", position: BoardPoint(x: 120, y: 700), createdAt: date.addingTimeInterval(5),
            size: BoardSize(width: 260, height: 200))
        return Board(items: [folder, sticky, note, loose, contact], freeTexts: [free])
    }

    /// O `board.json` de `legacyBoard()` gravado pela build anterior à tinta (formato 14), byte a byte.
    private static let legacyJSON = #"""
        {"formatVersion":14,"freeTexts":[{"createdAt":800000005.25,"id":"00000000-0000-4000-8000-000000000006",\#
        "position":{"x":120,"y":700},"size":{"height":200,"width":260},"text":"Anotação"}],\#
        "items":[{"createdAt":800000000.25,"id":"00000000-0000-4000-8000-000000000001","kind":"folder",\#
        "position":{"x":40,"y":60},"title":"Pasta"},{"createdAt":800000001.25,\#
        "id":"00000000-0000-4000-8000-000000000002","kind":"sticky","parentID":"00000000-0000-4000-8000-000000000001",\#
        "position":{"x":0,"y":0},"stickyColor":"yellow","text":"Post-it","title":"Post-it"},{"colorTag":"blue",\#
        "createdAt":800000002.25,"id":"00000000-0000-4000-8000-000000000003","kind":"text","position":{"x":300.5,\#
        "y":120},"text":"Texto da nota","title":"Nota"},{"createdAt":800000003.25,\#
        "id":"00000000-0000-4000-8000-000000000004","kind":"sticky","position":{"x":600,"y":40},"size":{"height":160,\#
        "width":200},"stickyColor":"pink","text":"Solto","title":"Solto"},{"contact":{"emails":[{"label":"casa",\#
        "value":"f@x.test"}],"familyName":"de Tal","givenName":"Fulana","phones":[]},"createdAt":800000004.25,\#
        "id":"00000000-0000-4000-8000-000000000005","kind":"contact","position":{"x":900,"y":300},"title":"Fulana"}]}
        """#

    /// Um mural só com uma nota com cor (versão 4), sem textos livres, como a build anterior à tinta o gravava.
    private static let legacyNoteJSON = #"""
        {"formatVersion":4,"items":[{"colorTag":"blue","createdAt":800000002.25,\#
        "id":"00000000-0000-4000-8000-000000000003","kind":"text","position":{"x":300.5,"y":120},\#
        "text":"Texto da nota","title":"Nota"}]}
        """#

    // MARK: Cor

    @Test("Cor em hexadecimal: #RRGGBB fica opaca, #RRGGBBAA guarda a opacidade, e a saída é sempre #RRGGBBAA maiúscula")
    func colorParsesAndPrintsHex() throws {
        let opaque = try #require(InkColor(hex: "#FF8000"))
        #expect(opaque == InkColor(red: 255, green: 128, blue: 0, alpha: 255))
        #expect(opaque.hex == "#FF8000FF")
        let translucent = try #require(InkColor(hex: "#1a2b3c80"))
        #expect(translucent == InkColor(red: 0x1A, green: 0x2B, blue: 0x3C, alpha: 0x80))
        #expect(translucent.hex == "#1A2B3C80")
        #expect(InkColor(hex: translucent.hex) == translucent)
        #expect(InkColor.black.hex == "#000000FF")
    }

    @Test(
        "Cor inválida não é lida",
        arguments: ["", "#", "FF8000", "#FF80", "#FF8000F", "#FF8000FF00", "#GG0000", "#+F0000", "#-F0000", "# F0000", "#ＦＦ0000"])
    func invalidColorIsRejected(_ text: String) {
        #expect(InkColor(hex: text) == nil)
    }

    /// Um traço em JSON com os campos dados, para conferir o que a leitura recusa.
    private static func strokeJSON(color: String = "#000000FF", points: [Double] = [1, 2], tool: String = "pen") throws -> String {
        let object: [String: Any] = [
            "color": color, "createdAt": 0, "id": id(100).uuidString, "points": points, "tool": tool, "width": 2,
        ]
        return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    @Test("Cor inválida no arquivo é um erro de leitura")
    func invalidColorFailsToDecode() throws {
        #expect(try Self.decodeRepositoryJSON(InkStroke.self, from: Self.strokeJSON()).color == .black, "controle: o JSON é válido")
        let json = try Self.strokeJSON(color: "azul")
        #expect(throws: DecodingError.self) { try Self.decodeRepositoryJSON(InkStroke.self, from: json) }
    }

    // MARK: Codificação

    @Test("O traço vai ao arquivo com os pontos em lista simples, a cor em texto e a ferramenta pelo nome, e volta igual")
    func strokeRoundTrips() throws {
        let stroke = Self.stroke(
            points: [BoardPoint(x: 10, y: 20), BoardPoint(x: 30.5, y: 40), BoardPoint(x: 0.1, y: 1e6)], width: 6, tool: .marker)
        let json = try Self.repositoryJSON(stroke)
        let expected = ##"""
            {"color":"#000000FF","createdAt":800000000.25,"id":"00000000-0000-4000-8000-000000000064",\##
            "points":[10,20,30.5,40,0.1,1000000],"tool":"marker","width":6}
            """##
        #expect(json == expected)
        #expect(try Self.decodeRepositoryJSON(InkStroke.self, from: json) == stroke)
    }

    @Test("A leitura aceita até o teto de coordenadas e falha acima dele, sem montar a lista inteira")
    func decodingCapsCoordinates() throws {
        let limit = InkStroke.maximumDecodedCoordinates
        let atLimit = try Self.strokeJSON(points: Array(repeating: 1, count: limit))
        #expect(try Self.decodeRepositoryJSON(InkStroke.self, from: atLimit).points.count == limit / 2)
        let above = try Self.strokeJSON(points: Array(repeating: 1, count: limit + 2))
        #expect(throws: DecodingError.self) { try Self.decodeRepositoryJSON(InkStroke.self, from: above) }
    }

    @Test("Gravar nunca lança: ponto não finito fica de fora e largura inválida vira a padrão")
    func encodingSkipsNonFiniteValues() throws {
        let raw = Self.stroke(
            points: [BoardPoint(x: 1, y: 1), BoardPoint(x: .nan, y: 2), BoardPoint(x: 3, y: .infinity), BoardPoint(x: 4, y: 4)],
            width: .nan, tool: .marker)
        let decoded = try Self.decodeRepositoryJSON(InkStroke.self, from: Self.repositoryJSON(raw))
        #expect(decoded.points == [BoardPoint(x: 1, y: 1), BoardPoint(x: 4, y: 4)])
        #expect(decoded.width == InkTool.marker.defaultWidth)
    }

    @Test("Coordenadas sem par ou ferramenta desconhecida são erro de leitura")
    func malformedStrokeFailsToDecode() throws {
        let odd = try Self.strokeJSON(points: [1, 2, 3])
        #expect(throws: DecodingError.self) { try Self.decodeRepositoryJSON(InkStroke.self, from: odd) }
        let tool = try Self.strokeJSON(tool: "lapis")
        #expect(throws: DecodingError.self) { try Self.decodeRepositoryJSON(InkStroke.self, from: tool) }
    }

    @Test("Mural com tinta vai e volta pelo arquivo com os traços na mesma ordem, e exige a versão 15")
    func boardWithInkRoundTrips() throws {
        var board = Self.legacyBoard()
        #expect(board.addStroke(Self.stroke(100)) == true)
        #expect(board.addStroke(Self.stroke(101, tool: .highlighter)) == true)
        #expect(board.formatVersion == 15)
        let decoded = try Self.decodeRepositoryJSON(Board.self, from: Self.repositoryJSON(board))
        #expect(decoded == board)
        #expect(decoded.ink.map(\.id) == [Self.id(100), Self.id(101)])
    }

    @Test("A versão atual do formato é a dos destaques de PDF, depois dos cartões ligados ao Mac, das ligações, das etiquetas e da tinta")
    func currentFormatVersionFollowsInk() {
        #expect(Board.currentFormatVersion == Board.highlightsFormatVersion)
        #expect(Board.highlightsFormatVersion > Board.integrationsFormatVersion)
        #expect(Board.integrationsFormatVersion > Board.connectorsFormatVersion)
        #expect(Board.connectorsFormatVersion > Board.tagsFormatVersion)
        #expect(Board.tagsFormatVersion > 15)
    }

    @Test("\"ink\": null no arquivo é lido como mural sem tinta")
    func nullInkDecodesAsEmpty() throws {
        let board = try Self.decodeRepositoryJSON(Board.self, from: #"{"formatVersion":4,"ink":null,"items":[]}"#)
        #expect(board.ink.isEmpty)
        #expect(board.formatVersion == 4, "a versão gravada fica como veio")
    }

    @Test("Pelo repositório de verdade: o mural sem tinta grava os bytes de antes, e o mural 15 vai e volta igual")
    func repositoryWritesLegacyBytesAndReadsInk() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MuralInkRepo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = BoardRepository(rootDirectory: root)

        let legacyID = BoardID()
        try await repository.save(
            id: legacyID, board: Self.legacyBoard(), workspace: .default, manifest: BoardManifest(id: legacyID, contentRevision: 1))
        let legacyBytes = try Data(contentsOf: await repository.packageURL(for: legacyID).appendingPathComponent("board.json"))
        #expect(String(decoding: legacyBytes, as: UTF8.self) == Self.legacyJSON)

        var inked = Self.legacyBoard()
        #expect(inked.addStroke(Self.stroke(100, points: [BoardPoint(x: -40, y: 12.5), BoardPoint(x: 80, y: 90)])) == true)
        let inkedID = BoardID()
        try await repository.save(
            id: inkedID, board: inked, workspace: .default, manifest: BoardManifest(id: inkedID, contentRevision: 1))
        let loaded = try #require(await repository.load(inkedID)).snapshot.board
        #expect(loaded == inked)
        #expect(loaded.formatVersion == 15)
    }

    @Test("Mural sem tinta grava os mesmos bytes da build anterior e continua na versão 14")
    func boardWithoutInkKeepsBytesAndVersion() throws {
        let board = Self.legacyBoard()
        #expect(board.formatVersion == 14)
        #expect(board.requiredFormatVersion == 14)
        #expect(try Self.repositoryJSON(board) == Self.legacyJSON)
        #expect(try Self.repositoryJSON(Board(items: [board.items[2]])) == Self.legacyNoteJSON)

        // E o arquivo antigo é lido sem tinta e regravado igual.
        let decoded = try Self.decodeRepositoryJSON(Board.self, from: Self.legacyJSON)
        #expect(decoded.ink.isEmpty)
        #expect(decoded == board)
        #expect(try Self.repositoryJSON(decoded) == Self.legacyJSON)
    }

    @Test("Apagar o último traço devolve o mural à versão que o resto do conteúdo exige, e os bytes voltam a ser os antigos")
    func removingLastStrokeRestoresVersion() throws {
        var board = Self.legacyBoard()
        #expect(board.addStroke(Self.stroke(100)) == true)
        #expect(board.formatVersion == 15)
        #expect(board.removeStrokes(ids: [Self.id(100)]) == 1)
        #expect(board.formatVersion == 14)
        #expect(try Self.repositoryJSON(board) == Self.legacyJSON)

        var plain = Board()
        #expect(plain.addStroke(Self.stroke(100)) == true)
        #expect(plain.formatVersion == 15, "só tinta já exige a versão 15")
        #expect(plain.clearInk() == 1)
        #expect(plain.formatVersion == 1)
    }

    // MARK: Normalização

    @Test("Normalizar tira pontos inválidos ou fora da faixa, mantém negativos, arredonda a um décimo e corrige a largura")
    func normalizationCleansPointsAndWidth() {
        let raw = Self.stroke(
            points: [
                BoardPoint(x: 10.04, y: 20.06), BoardPoint(x: .nan, y: 5), BoardPoint(x: -3, y: -0.01),
                BoardPoint(x: .infinity, y: 2), BoardPoint(x: 2e6, y: 7.25), BoardPoint(x: -250.55, y: -4_000),
                BoardPoint(x: 5, y: -1_000_000.1), BoardPoint(x: -1_000_000, y: 1_000_000),
            ], width: 500)
        let normalized = raw.normalized()
        #expect(
            normalized.points == [
                BoardPoint(x: 10, y: 20.1), BoardPoint(x: -3, y: 0), BoardPoint(x: -250.6, y: -4_000),
                BoardPoint(x: -1_000_000, y: 1_000_000),
            ], "fora de ±1_000_000 o ponto sai; o limite exato fica")
        #expect(normalized.points[1].y.sign == .plus, "nunca grava -0")
        #expect(normalized.width == InkStroke.widthRange.upperBound)
        #expect(Self.stroke(width: 0.1).normalized().width == InkStroke.widthRange.lowerBound)
        #expect(Self.stroke(width: .nan, tool: .highlighter).normalized().width == InkTool.highlighter.defaultWidth)
        #expect(normalized.normalized() == normalized, "normalizar de novo não muda nada")
    }

    @Test("Traço com pontos demais é reduzido por igual, sem perder o primeiro nem o último")
    func normalizationCapsPoints() {
        let count = InkStroke.maximumPoints * 2 + 1
        let points = (0..<count).map { BoardPoint(x: Double($0), y: 1) }
        let normalized = Self.stroke(points: points).normalized()
        #expect(normalized.points.count == InkStroke.maximumPoints)
        #expect(normalized.points.first == points.first)
        #expect(normalized.points.last == points.last)
    }

    // MARK: Board

    @Test("Pôr um traço: normaliza, vai por cima e recusa vazio, id repetido e mural cheio")
    func addStrokeRules() {
        var board = Board()
        #expect(board.addStroke(Self.stroke(100, points: [BoardPoint(x: -5, y: 3.33)])) == true)
        #expect(board.ink.first?.points == [BoardPoint(x: -5, y: 3.3)], "a folga à esquerda da origem vale para a tinta")
        #expect(board.addStroke(Self.stroke(101)) == true)
        #expect(board.ink.map(\.id) == [Self.id(100), Self.id(101)], "o novo fica no fim da lista, por cima")

        let before = board
        #expect(board.addStroke(Self.stroke(102, points: [])) == false)
        #expect(board.addStroke(Self.stroke(103, points: [BoardPoint(x: .nan, y: 0)])) == false)
        #expect(board.addStroke(Self.stroke(104, points: [BoardPoint(x: 0, y: 2e6)])) == false, "só ponto fora da faixa")
        #expect(board.addStroke(Self.stroke(100)) == false, "id repetido")
        #expect(board == before)

        var full = Board()
        full.ink = (0..<Board.maximumInkStrokes).map { Self.stroke(1_000 + $0) }
        let fullBefore = full
        #expect(full.addStroke(Self.stroke(99)) == false)
        #expect(full == fullBefore)
    }

    /// Um mural com a tinta no teto de pontos: traços cheios que dividem a mesma lista de pontos, sem gastar memória à toa.
    static func boardAtPointLimit() -> Board {
        let points = Array(repeating: BoardPoint(x: 1, y: 1), count: InkStroke.maximumPoints)
        var board = Board()
        board.ink = (0..<(Board.maximumInkPoints / InkStroke.maximumPoints)).map { stroke(2_000 + $0, points: points) }
        return board
    }

    @Test("A tinta tem teto de pontos somando os traços: o traço que passaria fica de fora")
    func addStrokeRespectsPointBudget() {
        var board = Self.boardAtPointLimit()
        #expect(board.inkPointCount == Board.maximumInkPoints)
        let before = board
        #expect(board.addStroke(Self.stroke(100, points: [BoardPoint(x: 5, y: 5)])) == false)
        #expect(board == before)

        #expect(board.removeStrokes(ids: [Self.id(2_000)]) == 1)
        #expect(board.addStroke(Self.stroke(100, points: [BoardPoint(x: 5, y: 5)])) == true, "com espaço, entra de novo")
        #expect(board.inkPointCount == Board.maximumInkPoints - InkStroke.maximumPoints + 1)
    }

    @Test("Apagar traços ignora ids desconhecidos e não mexe na versão quando nada sai")
    func removeStrokesIgnoresUnknownIDs() {
        var board = Board(ink: [Self.stroke(100), Self.stroke(101), Self.stroke(102)])
        board.formatVersion = 0
        let before = board
        #expect(board.removeStrokes(ids: [UUID()]) == 0)
        #expect(board.removeStrokes(ids: []) == 0)
        #expect(board == before, "sem efeito, a versão antiga fica")
        #expect(board.removeStrokes(ids: [Self.id(100), Self.id(102), UUID()]) == 2)
        #expect(board.ink.map(\.id) == [Self.id(101)])
        #expect(board.formatVersion == 15)

        var empty = Board()
        empty.formatVersion = 0
        #expect(empty.clearInk() == 0)
        #expect(empty.formatVersion == 0)
    }
}

@Suite("Traços de tinta no modelo do mural")
@MainActor
struct InkStrokeModelTests {
    private func stroke(_ points: [BoardPoint] = [BoardPoint(x: 100, y: 100), BoardPoint(x: 2_000, y: 3_000)]) -> InkStroke {
        // Em segundos inteiros, porque o `BoardStore` grava datas em ISO-8601 sem frações.
        InkStroke(points: points, width: 10, color: .black, tool: .marker, createdAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private func makeStore() -> (store: BoardStore, directory: URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralInk-\(UUID().uuidString)", isDirectory: true)
        return (BoardStore(directory: directory), directory)
    }

    @Test("Pôr, apagar e limpar a tinta grava no disco e reabre igual")
    func lifecyclePersists() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(store: store, seedIfEmpty: false)
        let first = stroke()
        let second = stroke([BoardPoint(x: 5, y: 5)])
        let third = stroke([BoardPoint(x: 9, y: 9)])
        #expect(model.addStroke(first))
        #expect(model.addStroke(second))
        #expect(model.addStroke(third))
        #expect(try store.load()?.ink.map(\.id) == [first.id, second.id, third.id])

        #expect(model.removeStrokes(ids: [second.id]))
        #expect(model.removeStrokes(ids: [second.id]) == false, "já tinha saído")
        #expect(try store.load()?.ink.map(\.id) == [first.id, third.id])
        #expect(BoardModel(store: store, seedIfEmpty: false).board == model.board)

        #expect(model.clearInk())
        #expect(model.clearInk() == false, "não havia mais tinta")
        #expect(try store.load()?.ink.isEmpty == true)
        #expect(model.board.formatVersion == 1)
    }

    @Test("O mural cheio recusa o traço novo e explica")
    func fullBoardRefusesWithMessage() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        var board = Board()
        board.ink = (0..<Board.maximumInkStrokes).map { _ in stroke() }
        let model = BoardModel(board: board, store: store, persistence: .deferred)
        #expect(model.addStroke(stroke()) == false)
        #expect(model.board.ink.count == Board.maximumInkStrokes)
        #expect(model.lastError != nil)
    }

    @Test("A tinta no teto de pontos recusa o traço novo e explica")
    func pointBudgetRefusesWithMessage() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: InkStrokeTests.boardAtPointLimit(), store: store, persistence: .deferred)
        #expect(model.addStroke(stroke([BoardPoint(x: 5, y: 5)])) == false)
        #expect(model.board.inkPointCount == Board.maximumInkPoints)
        #expect(model.lastError?.contains("pontos") == true)
    }

    @Test("Com a gravação suspensa, desenhar é recusado e explica")
    func suspendedPersistenceRefusesDrawing() throws {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        // Uma pasta no lugar de board.json: a leitura falha sem ser corrupção, e o modelo suspende a gravação.
        try FileManager.default.createDirectory(at: store.fileURL, withIntermediateDirectories: true)
        let model = BoardModel(store: store, seedIfEmpty: false)
        try #require(model.isPersistenceSuspended)
        model.lastError = nil
        #expect(model.addStroke(stroke()) == false)
        #expect(model.board.ink.isEmpty)
        #expect(model.lastError?.contains("suspensa") == true)
    }

    @Test("A caixa da tinta fica guardada enquanto só cartões e textos mudam, e é refeita quando a tinta muda")
    func inkBoundsCacheFollowsInk() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(), store: store, persistence: .deferred)
        #expect(model.addStroke(stroke()))
        #expect(model.rootExtent == BoardSize(width: 2_005, height: 3_005))
        let cached = model.inkBoundsCache
        #expect(cached != nil)

        model.createFreeText("perto", at: BoardPoint(x: 10, y: 10))
        #expect(model.inkBoundsCache == cached, "um texto novo não refaz a caixa da tinta")
        #expect(model.rootExtent == BoardSize(width: 2_005, height: 3_005))

        #expect(model.addStroke(stroke([BoardPoint(x: 5_000, y: 10)])))
        #expect(model.inkBoundsCache == nil, "a tinta mudou: a caixa é refeita na próxima leitura")
        #expect(model.rootExtent == BoardSize(width: 5_005, height: 3_005))
    }

    @Test("A extensão do mural inclui a caixa dos traços, com metade da largura")
    func rootExtentIncludesInk() {
        let (store, directory) = makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(), store: store, persistence: .deferred)
        #expect(model.rootExtent == BoardSize(width: 0, height: 0))
        #expect(model.addStroke(stroke()))
        #expect(model.rootExtent == BoardSize(width: 2_005, height: 3_005))
        #expect(model.clearInk())
        #expect(model.rootExtent == BoardSize(width: 0, height: 0))
    }
}
