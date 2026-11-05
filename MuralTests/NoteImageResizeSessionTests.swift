import CoreGraphics
import Foundation
import MuralKit
import StretchText
import Testing

@testable import Mural

@Suite("Tamanho da imagem na nota, pela sessão")
@MainActor
struct NoteImageResizeSessionTests {
    private static let name = "5B0F4C2E-8C0B-4B1F-9D75-3E1A7F2A9C01.png"
    private static let body = "Antes\n\n![Foto](\(name))\n\nDepois"
    private static let half = "Antes\n\n![Foto](\(name) \"50%\")\n\nDepois"

    private func makeSession(directory: URL) async throws -> (BoardWindowSession, UUID) {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Notas")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        try await makeReady(session)
        let model = try #require(session.model)
        let id = model.createNote().id
        model.updateNote(id, title: "Obra", text: Self.body)
        return (session, id)
    }

    private func makeReady(_ session: BoardWindowSession) async throws {
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let target = session.zoom.scrollRequest?.point ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
    }

    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralNoteImage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func withUndo(_ session: BoardWindowSession) -> UndoManager {
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo
        return undo
    }

    @Test("Redimensionar grava o título uma vez; desfazer e refazer trocam o texto")
    func resizeUndoRedo() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let undo = withUndo(session)
        undo.beginUndoGrouping()
        #expect(session.resizeNoteImage(id, source: Self.name, toPercent: 50))
        undo.endUndoGrouping()
        #expect(session.model?.item(id: id)?.text == Self.half)
        #expect(undo.undoActionName == "Redimensionar Imagem")
        // O mesmo tamanho não muda nada nem empilha outra entrada.
        #expect(!session.resizeNoteImage(id, source: Self.name, toPercent: 50))
        undo.undo()
        #expect(session.model?.item(id: id)?.text == Self.body)
        #expect(!undo.canUndo)
        undo.redo()
        #expect(session.model?.item(id: id)?.text == Self.half)
        await session.handleWindowWillClose()
    }

    @Test("Mural só para ver recusa")
    func readOnlyRefuses() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        session.model?.isReadOnly = true
        #expect(!session.resizeNoteImage(id, source: Self.name, toPercent: 50))
        #expect(session.model?.item(id: id)?.text == Self.body)
        await session.handleWindowWillClose()
    }

    @Test("Imagem que a nota não cita não muda nada")
    func unknownSourceRefuses() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let other = "7C1D5E3F-9D1C-4C2A-8E86-4F2B8A3BAD02.jpg"
        #expect(!session.resizeNoteImage(id, source: other, toPercent: 50))
        #expect(session.model?.item(id: id)?.text == Self.body)
        await session.handleWindowWillClose()
    }

    @Test("Desfazer depois de editar o texto da nota avisa e não passa por cima")
    func undoAfterTextEditWarns() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let undo = withUndo(session)
        undo.beginUndoGrouping()
        #expect(session.resizeNoteImage(id, source: Self.name, toPercent: 50))
        undo.endUndoGrouping()
        let edited = Self.half + "\n\nmais"
        session.model?.updateNote(id, title: "Obra", text: edited)
        undo.undo()
        #expect(session.model?.item(id: id)?.text == edited)
        #expect(session.model?.lastError?.contains("desfazer") == true)
        await session.handleWindowWillClose()
    }

    @Test("Com rascunho aberto o desfazer não aplica e avisa")
    func undoWithDraftWarns() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let undo = withUndo(session)
        undo.beginUndoGrouping()
        #expect(session.resizeNoteImage(id, source: Self.name, toPercent: 50))
        undo.endUndoGrouping()
        session.setNoteDraft(NoteDraft(title: "Obra", text: Self.half + "x"), for: id)
        undo.undo()
        #expect(session.model?.item(id: id)?.text == Self.half)
        #expect(session.model?.lastError?.contains("em edição") == true)
        await session.handleWindowWillClose()
    }

    @Test("Dois redimensionamentos seguidos desfazem um a um")
    func twoResizes() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let undo = withUndo(session)
        for percent in [50, 25] {
            undo.beginUndoGrouping()
            #expect(session.resizeNoteImage(id, source: Self.name, toPercent: percent))
            undo.endUndoGrouping()
        }
        undo.undo()
        #expect(session.model?.item(id: id)?.text == Self.half)
        undo.undo()
        #expect(session.model?.item(id: id)?.text == Self.body)
        await session.handleWindowWillClose()
    }

    @Test("Sem mudança real não grava nem empilha desfazer")
    func noChangeNoUndo() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, id) = try await makeSession(directory: directory)
        let undo = withUndo(session)
        #expect(!session.resizeNoteImage(id, source: Self.name, toPercent: 100))
        #expect(!undo.canUndo)
        await session.handleWindowWillClose()
    }
}
