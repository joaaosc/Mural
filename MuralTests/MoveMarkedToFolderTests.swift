import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// Cartão › Mover Marcados para a Pasta: o caminho sem arrasto para guardar os marcados numa pasta.
@Suite("Mover marcados para a pasta, sem arrastar")
@MainActor
struct MoveMarkedToFolderTests {
    private struct Fixture {
        let directory: URL
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager
        let first: BoardItem
        let second: BoardItem
        let folder: BoardItem
    }

    private static let inkSuite = "MuralMoveMarkedTests"

    /// Um mural pronto (a janela só aceita comandos depois de restaurar a rolagem), dois cartões e uma pasta soltos.
    private func makeFixture() async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralMoveMarked-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Mover")
        let inkDefaults = try #require(UserDefaults(suiteName: Self.inkSuite))
        inkDefaults.removePersistentDomain(forName: Self.inkSuite)
        let session = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: library), inkDefaults: inkDefaults)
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
        let first = try #require(model.importText("Primeiro", as: .text))
        let second = model.createSticky()
        let folder = model.createFolder(named: "Pasta")
        session.captureBoardIfNeeded()
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo
        return Fixture(
            directory: directory, session: session, model: model, undo: undo, first: first, second: second, folder: folder)
    }

    @Test("O menu oferece a pasta com cartões marcados, e nada sem marcados, só com a própria pasta marcada ou sem permissão")
    func destinations() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let actions = FocusedBoardActions()
        actions.session = fixture.session

        #expect(actions.markedFolderDestinations.isEmpty, "sem marcados o item fica apagado")

        fixture.session.select([fixture.first.id, fixture.second.id])
        #expect(actions.markedFolderDestinations.map(\.id) == [fixture.folder.id])
        #expect(actions.markedFolderDestinations.map(\.title) == ["Pasta"])

        fixture.session.select([fixture.folder.id])
        #expect(actions.markedFolderDestinations.isEmpty, "a pasta marcada não é destino de si mesma")

        fixture.session.select([fixture.first.id, fixture.second.id])
        fixture.model.isReadOnly = true
        #expect(actions.markedFolderDestinations.isEmpty, "mural só leitura não move")
    }

    @Test("Mover os marcados guarda todos na pasta, com um desfazer só")
    func movesTheGroup() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.session.select([fixture.first.id, fixture.second.id])

        fixture.undo.beginUndoGrouping()
        let moved = fixture.session.moveMarkedIntoFolder(fixture.folder.id)
        fixture.undo.endUndoGrouping()

        #expect(moved == 2)
        #expect(fixture.model.item(id: fixture.first.id)?.parentID == fixture.folder.id)
        #expect(fixture.model.item(id: fixture.second.id)?.parentID == fixture.folder.id)
        #expect(fixture.undo.undoActionName == "Mover para a Pasta")

        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.first.id)?.parentID == nil)
        #expect(fixture.model.item(id: fixture.second.id)?.parentID == nil)
    }

    @Test("Um destino que não está na lista não move nada")
    func refusesAnUnlistedDestination() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        fixture.session.select([fixture.first.id])
        #expect(fixture.session.moveMarkedIntoFolder(UUID()) == 0)
        #expect(fixture.session.moveMarkedIntoFolder(fixture.second.id) == 0, "um cartão que não é pasta não recebe")
        #expect(fixture.model.item(id: fixture.first.id)?.parentID == nil)
    }
}
