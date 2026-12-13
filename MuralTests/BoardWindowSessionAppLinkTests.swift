import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Cartões de app numa sessão", .serialized)
@MainActor
struct BoardWindowSessionAppLinkTests {
    private func makeSession(_ directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Apps")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        try #require(session.restorationPhase == .ready)
        return session
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralApps-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func draft(_ text: String, title: String? = nil) throws -> AppLinkDraft {
        let url = try #require(URL(string: text))
        return try #require(AppLinkClassifier.classify(url, title: title))
    }

    @Test("Importar cria o cartão e o desfazer o remove; refazer o devolve")
    func importAndUndo() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo

        undo.beginUndoGrouping()
        let created = session.importAppLinks([try draft("applenotes://showNote?identifier=A", title: "Lista")], into: nil)
        undo.endUndoGrouping()
        #expect(created.count == 1)
        #expect(model.item(id: created[0])?.appLink?.app == .notes)
        #expect(undo.undoActionName == "Adicionar Notas")

        undo.undo()
        #expect(model.item(id: created[0]) == nil)
        undo.redo()
        #expect(model.item(id: created[0]) != nil)
    }

    @Test("O cartão criado, e o devolvido pelo refazer, ganham o momento de chegada")
    func arrivalMoments() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo

        undo.beginUndoGrouping()
        let created = session.importAppLinks([try draft("shortcuts://run-shortcut?name=Resumo")], into: nil)
        undo.endUndoGrouping()
        let id = try #require(created.first)
        let first = try #require(session.moments.moment(for: id))
        #expect(first.kind == .arrival)

        undo.undo()
        undo.redo()
        let again = try #require(session.moments.moment(for: id))
        #expect(again.kind == .arrival && again.serial > first.serial)
    }

    @Test("Link repetido na mesma pasta não vira outro cartão")
    func dedupe() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let one = try draft("shortcuts://run-shortcut?name=Resumo")
        #expect(session.importAppLinks([one], into: nil).count == 1)
        #expect(session.importAppLinks([one], into: nil).isEmpty)
        #expect(session.addAppLink(draft: one, into: nil, at: nil) == "Este item já está no mural.")
    }

    @Test("Mural próprio só sem zona compartilhada e sem ter vindo de arquivo, com ou sem permissão")
    func ownBoard() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        #expect(session.isOwnBoard(imported: false))
        #expect(!session.isOwnBoard(imported: true))
        #if DEBUG
        try await session.setCloud(
            BoardCloudInfo(database: .shared, zoneName: "z", zoneOwnerName: "o", ownerDisplayName: "Ana", permission: .readOnly))
        #expect(!session.isOwnBoard(imported: false))
        #endif
    }
}
