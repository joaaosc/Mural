import CoreGraphics
import Foundation
import MuralKit
import MuralSync
import Testing

@testable import Mural

@Suite("Proteção de diagramas ilegíveis na sessão do mural")
@MainActor
struct DiagramSessionTests {
    private struct Fixture {
        let directory: URL
        let session: BoardWindowSession
        let model: BoardModel
        /// O repositório do mural, para ler o `board.json` como a próxima abertura o leria.
        let repository: BoardRepository
        /// O `board.json` do mural no disco.
        let boardFile: URL
    }

    private static let inkSuite = "MuralDiagramSessionTests"

    /// - Parameters:
    ///   - withUnreadableDiagram: grava antes no `board.json` um diagrama com forma desconhecida (como uma versão futura), à frente
    ///     de `items` e `diagrams`, que continuam legíveis.
    private func makeFixture(
        withUnreadableDiagram: Bool = false, items: [BoardItem] = [], diagrams: [BoardDiagram] = []
    ) async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralDiagrams-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Diagramas")
        let inkDefaults = try #require(UserDefaults(suiteName: Self.inkSuite))
        inkDefaults.removePersistentDomain(forName: Self.inkSuite)
        let session = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: library), inkDefaults: inkDefaults)
        let repository = try await library.repository(for: route)
        let boardFile = await repository.packageURL(for: session.boardID).appendingPathComponent("board.json")
        if withUnreadableDiagram {
            // Gravado pelo próprio repositório (o formato das datas é o dele), com a forma trocada só no primeiro diagrama.
            let unreadable = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "futuro")]))
            try await repository.save(
                id: session.boardID, board: Board(items: items, diagrams: [unreadable] + diagrams), workspace: .default,
                manifest: BoardManifest(id: session.boardID, name: "Diagramas", contentRevision: 1))
            var json = String(decoding: try Data(contentsOf: boardFile), as: UTF8.self)
            json.replaceSubrange(try #require(json.range(of: "\"rectangle\"")), with: "\"hexagon\"")
            try Data(json.utf8).write(to: boardFile)
        }
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let target = session.restoreTarget ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target, containerSize: metrics.containerSize, contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
        let model = try #require(session.model)
        return Fixture(
            directory: directory, session: session, model: model, repository: repository, boardFile: boardFile)
    }

    @Test("Diagrama ilegível: a janela não edita nem grava o mural até a pessoa remover o diagrama, e depois volta a editar")
    func unreadableDiagramKeepsTheWindowReadOnlyUntilDiscarded() async throws {
        let fixture = try await makeFixture(withUnreadableDiagram: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        #expect(fixture.model.unreadableDiagramCount == 1)
        #expect(fixture.model.isReadOnly && !session.canEdit && !session.canDraw, "a permissão do iCloud não tira a proteção")
        #expect(session.createCard(.text) == nil)

        #expect(session.discardUnreadableDiagrams())
        #expect(!fixture.model.isReadOnly && session.canEdit && session.canDraw)
        #expect(session.createCard(.text) != nil)
        #expect(!session.discardUnreadableDiagrams(), "não há mais o que remover")
    }

    @Test("Diagrama ilegível: o que muda sozinho (frases curtas) não regrava o arquivo, que sairia sem o diagrama")
    func automaticChangesDoNotRewriteABoardWithAnUnreadableDiagram() async throws {
        let note = BoardItem(kind: .text, title: "Nota", text: "Primeira frase longa. Segunda frase longa.")
        let fixture = try await makeFixture(withUnreadableDiagram: true, items: [note])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = try Data(contentsOf: fixture.boardFile)

        // Uma mudança que não vem da pessoa: guarda frases curtas no cartão e captura o mural.
        let source = try #require(NoteFolding.source(of: note))
        #expect(fixture.model.setKeySentences(KeySentenceRecord(source: source, choices: [:]), for: note.id))
        fixture.session.captureBoardIfNeeded()
        await fixture.session.flushAndPrepareToLeave()
        #expect(try Data(contentsOf: fixture.boardFile) == before, "o arquivo continua com o diagrama que não foi lido")
    }

    #if DEBUG
    @Test("Diagrama ilegível: o que chega do iCloud é recusado como gravação suspensa, e o arquivo fica intacto")
    func remoteChangesToABoardWithAnUnreadableDiagramAreRefusedAsSuspended() async throws {
        let fixture = try await makeFixture(withUnreadableDiagram: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = try Data(contentsOf: fixture.boardFile)
        let arrival = BoardItem(kind: .text, title: "Chegou", position: BoardPoint(x: 100, y: 100), text: "de lá")
        let received = ReceivedChanges(
            changes: RemoteBoardChanges(savedItems: [arrival]), previousBase: fixture.model.board, name: nil, previousBaseName: nil)

        // A recusa própria é o que faz o coordenador não buscar a zona inteira de novo a cada busca.
        await #expect(throws: BoardSyncHostError.persistenceSuspended) { try await fixture.session.applyRemote(received) }
        #expect(try Data(contentsOf: fixture.boardFile) == before)
        #expect(fixture.model.board.items.isEmpty)
    }
    #endif

    @Test("Remover os diagramas ilegíveis grava logo: reaberto do disco, o mural vem sem aviso e com os diagramas legíveis")
    func discardingUnreadableDiagramsIsWrittenEvenWithReadableOnesLeft() async throws {
        let good = BoardDiagram(position: BoardPoint(x: 40, y: 40), diagram: Diagram(nodes: [.init(id: "G", label: "legível")]))
        let fixture = try await makeFixture(withUnreadableDiagram: true, diagrams: [good])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        #expect(fixture.model.board.diagrams.map(\.id) == [good.id] && fixture.model.unreadableDiagramCount == 1)

        #expect(fixture.session.discardUnreadableDiagrams())
        await fixture.session.flushAndPrepareToLeave()
        // Reaberto do disco, como na próxima abertura do app.
        let board = try #require(try await fixture.repository.load(fixture.session.boardID)?.snapshot.board)
        let reopened = BoardModel(
            board: board, store: BoardStore(directory: fixture.boardFile.deletingLastPathComponent()), persistence: .deferred)
        #expect(reopened.unreadableDiagramCount == 0 && reopened.lastError == nil, "sem o aviso do diagrama ilegível")
        #expect(board.diagrams.map(\.id) == [good.id], "os diagramas legíveis ficam")
    }
}
