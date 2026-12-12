import Foundation
import Testing

@testable import MuralKit

@Suite struct BoardDiagramTests {
    @Test func encodingAndChanges() throws {
        let empty = Board()
        let encoded = try JSONEncoder().encode(empty)
        #expect(!String(decoding: encoded, as: UTF8.self).contains("diagrams"))
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Olá")]))
        let board = Board(diagrams: [group])
        #expect(board.requiredFormatVersion == 20)
        #expect(try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board)) == board)
        #expect(BoardChanges.between(empty, board).savedDiagramIDs == [group.id])
    }

    @Test func simultaneousChangesKeepBoth() {
        let original = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Original")]))
        var local = original
        local.diagram.nodes[0].label = "Local"
        var remote = original
        remote.diagram.nodes[0].label = "Remoto"
        let result = BoardMerge.apply(.init(savedDiagrams: [remote]), to: Board(diagrams: [local]), base: Board(diagrams: [original]))
        #expect(Set(result.board.diagrams.map { $0.diagram.nodes[0].label }) == ["Local", "Remoto"])
        #expect(result.conflictCopies.count == 1)
    }

    @Test func withoutBaseADifferentRemoteDiagramMakesAConflictCopy() {
        let original = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Original")]))
        var local = original
        local.diagram.nodes[0].label = "Local"
        var remote = original
        remote.diagram.nodes[0].label = "Remoto"
        let result = BoardMerge.apply(.init(savedDiagrams: [remote]), to: Board(diagrams: [local]), base: Board())
        #expect(Set(result.board.diagrams.map { $0.diagram.nodes[0].label }) == ["Local", "Remoto"])
        #expect(result.conflictCopies.count == 1)
    }

    @Test func summaryCountsDiagrams() {
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "A")]))
        #expect(BoardSummary.make(from: Board(diagrams: [group])).diagramCount == 1)
        #expect(BoardSummary.make(from: Board()).diagramCount == 0)
    }

    @Test func boardWithoutDiagramsKeepsItsBytes() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var board = Board()
        let plain = try encoder.encode(board)
        let group = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "Olá")]))
        board.diagrams.append(group)
        board.formatVersion = board.requiredFormatVersion
        board.diagrams.removeAll()
        board.formatVersion = board.requiredFormatVersion
        #expect(try encoder.encode(board) == plain, "sem o último diagrama, o arquivo é o de antes, na mesma versão")
    }

    @Test @MainActor func fileRoundTripKeepsDiagram() throws {
        let group = BoardDiagram(
            position: BoardPoint(x: 10, y: 20),
            diagram: Diagram(
                nodes: [
                    .init(
                        id: "A", label: "Ação 日本", fontName: "Helvetica", fontSize: 18,
                        style: .init(fill: "#A1B2C3", stroke: "#123456", color: "#010203")), .init(id: "B", label: "B", x: 200),
                ],
                edges: [.init(source: "A", target: "B", label: "sim")]))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDiagram-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        try store.save(Board(diagrams: [group]))
        let model = BoardModel(store: store, seedIfEmpty: false)
        let sticky = model.createSticky()
        let loaded = try #require(try store.load())
        #expect(loaded.diagrams.map(\.id) == [group.id])
        #expect(loaded.diagrams.map(\.diagram) == [group.diagram] && loaded.diagrams.map(\.position) == [group.position])
        #expect(loaded.formatVersion == 20)
        #expect(loaded.items.count == 1)

        let beforeCreation = BoardEdit.Snapshot.absent(itemIDs: [sticky.id])
        let edit = try #require(model.edit(since: beforeCreation))
        #expect(model.revert(edit) != nil)
        let afterUndo = try #require(try store.load())
        #expect(afterUndo.items.isEmpty && afterUndo.diagrams == loaded.diagrams)
    }

    @Test @MainActor func unreadableDiagramKeepsTheFileUntouched() throws {
        let good = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "ok")]))
        let bad = BoardDiagram(diagram: Diagram(nodes: [.init(id: "B", label: "longe")]))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var json = String(decoding: try encoder.encode(Board(diagrams: [bad, good])), as: UTF8.self)
        // Uma forma desconhecida no primeiro diagrama, escrita direto no JSON (como faria uma versão futura).
        json.replaceSubrange(try #require(json.range(of: "\"rectangle\"")), with: "\"hexagon\"")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDiagram-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: store.fileURL)
        let before = try Data(contentsOf: store.fileURL)

        let model = BoardModel(store: store, seedIfEmpty: false)
        #expect(model.board.diagrams.map(\.id) == [good.id], "o resto do mural continua à vista")
        #expect(model.board.unreadableDiagramCount == 1)
        #expect(model.isPersistenceSuspended)
        #expect(model.lastError != nil)
        // Tentativas de editar não gravam nada.
        _ = model.createSticky()
        #expect(try Data(contentsOf: store.fileURL) == before)
    }

    /// O `board.json` de um mural com um diagrama bom e outro com forma desconhecida (como gravaria uma versão futura).
    private func unreadableBoardJSON(good: BoardDiagram) throws -> Data {
        let bad = BoardDiagram(diagram: Diagram(nodes: [.init(id: "B", label: "longe")]))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var json = String(decoding: try encoder.encode(Board(diagrams: [bad, good])), as: UTF8.self)
        json.replaceSubrange(try #require(json.range(of: "\"rectangle\"")), with: "\"hexagon\"")
        return Data(json.utf8)
    }

    @Test @MainActor func permissionFromTheWindowDoesNotLiftTheUnreadableProtection() throws {
        let good = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "ok")]))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let board = try decoder.decode(Board.self, from: try unreadableBoardJSON(good: good))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDiagram-\(UUID().uuidString)", isDirectory: true)
        let model = BoardModel(board: board, store: BoardStore(directory: directory), persistence: .deferred)

        // A janela põe a permissão do iCloud logo depois de criar o modelo; num mural próprio, ela é "pode editar".
        model.isReadOnly = false
        #expect(model.isReadOnly, "com um diagrama ilegível, o mural continua só leitura")
        _ = model.createSticky()
        #expect(model.board.items.isEmpty, "nada muda: a janela gravaria o mural sem o diagrama que não foi lido")
        #expect(model.unreadableDiagramCount == 1)
    }

    @Test @MainActor func discardingUnreadableDiagramsIsTheWayOut() throws {
        let good = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "ok")]))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDiagram-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try unreadableBoardJSON(good: good).write(to: store.fileURL)
        let model = BoardModel(store: store, seedIfEmpty: false)
        let message = try #require(model.lastError)
        #expect(message.contains("Informações do Mural"), "o aviso diz onde está a saída: \(message)")

        #expect(model.discardUnreadableDiagrams(), "com o consentimento da pessoa")
        #expect(!model.isReadOnly && !model.isPersistenceSuspended && model.unreadableDiagramCount == 0)
        #expect(model.lastError == nil, "o aviso do diagrama ilegível sai")
        let reread = try #require(try store.load())
        #expect(reread.diagrams.map(\.id) == [good.id] && reread.unreadableDiagramCount == 0, "o arquivo é regravado sem ele")
        #expect(!model.discardUnreadableDiagrams(), "não há mais o que tirar")

        // E o mural volta a gravar o que a pessoa faz.
        _ = model.createSticky()
        let edited = try #require(try store.load())
        #expect(edited.items.count == 1 && edited.diagrams == reread.diagrams)
    }

    @Test func sessionWritesTheBoardWhenOnlyTheUnreadableCountChanges() async throws {
        let good = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "ok")]))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let board = try decoder.decode(Board.self, from: try unreadableBoardJSON(good: good))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDiagram-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = BoardRepository(rootDirectory: directory)
        let id = BoardID()
        let session = BoardSession(
            snapshot: BoardRepositorySnapshot(manifest: BoardManifest(id: id), board: board), repository: repository)

        // O que `BoardModel.discardUnreadableDiagrams()` entrega: o mesmo mural (igual pela igualdade), sem os ilegíveis.
        var cleared = board
        cleared.unreadableDiagramCount = 0
        #expect(cleared == board)
        try await session.update(board: cleared)
        #expect(await session.isDirty, "tirar os ilegíveis é mudança a gravar")
        try await session.flush()
        let reread = try #require(try await repository.load(id)?.snapshot.board)
        #expect(reread.unreadableDiagramCount == 0 && reread.diagrams.map(\.id) == [good.id])
    }

    @Test func readingCountsDiagramsItCouldNotRead() throws {
        let good = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "ok")]))
        let bad = BoardDiagram(diagram: Diagram(nodes: [.init(id: "B", label: "x")]))
        var json = String(decoding: try JSONEncoder().encode(Board(diagrams: [bad, good])), as: UTF8.self)
        json.replaceSubrange(try #require(json.range(of: "\"rectangle\"")), with: "\"hexagon\"")
        let board = try JSONDecoder().decode(Board.self, from: Data(json.utf8))
        #expect(board.diagrams.map(\.id) == [good.id])
        #expect(board.unreadableDiagramCount == 1)
        #expect(Board(diagrams: [good]) == Board(diagrams: [good]))
    }

    @Test func emptyDiagramStillReads() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDiagram-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = BoardStore(directory: directory)
        let empty = BoardDiagram(diagram: Diagram())
        try store.save(Board(diagrams: [empty]))
        let loaded = try #require(try store.load())
        #expect(loaded.diagrams.map(\.id) == [empty.id] && loaded.unreadableDiagramCount == 0)
    }

    @Test func diagramCeilingsAreEnforced() {
        var node = Diagram.Node(id: "A", label: "A")
        node.x = 5_000_000
        #expect(!BoardDiagram(diagram: Diagram(nodes: [node])).isValid)
        #expect(!BoardDiagram(position: BoardPoint(x: 50_000_000, y: 0), diagram: Diagram(nodes: [.init(id: "A", label: "A")])).isValid)
        let many = (0...1_000).map { Diagram.Node(id: "N\($0)", label: "n") }
        #expect(!BoardDiagram(diagram: Diagram(nodes: many)).isValid)
    }

}
