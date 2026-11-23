import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

/// A escolha de dobrar os parágrafos de uma nota é do estado de visualização do mural: grava com ele, volta ao reabrir e some
/// com a nota.
@Suite("Escolha de dobra por nota, pela sessão")
@MainActor
struct NoteFoldChoiceSessionTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralNoteFold-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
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

    /// Uma sessão pronta com uma nota de dois parágrafos de duas frases.
    private func makeSession(_ library: BoardLibrary, route: BoardRoute) async throws -> (BoardWindowSession, UUID) {
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        try await makeReady(session)
        let model = try #require(session.model)
        let id = model.createNote().id
        model.updateNote(id, title: "Nota", text: "Primeira frase. Segunda frase.\n\nTerceira frase. Quarta frase.")
        session.captureBoardIfNeeded()
        return (session, id)
    }

    @Test("Alternar a escolha da nota grava o valor explícito, e o mural reaberto o traz de volta")
    func choiceIsSavedAndReloaded() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Dobra")
        let (first, note) = try await makeSession(library, route: route)
        #expect(first.foldOverrides.isEmpty)

        first.setFoldsParagraphs(false, for: note)
        #expect(first.foldOverrides == [note: false])
        first.setFoldsParagraphs(true, for: note)
        #expect(first.foldOverrides == [note: true], "o valor explícito fica, mesmo igual ao padrão")
        first.setFoldsParagraphs(false, for: note)
        await first.handleWindowWillClose()

        let second = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await second.load()
        #expect(second.foldOverrides == [note: false])
        #expect(second.workspace.foldOverrides == [note: false])
        await second.handleWindowWillClose()
    }

    @Test("Apagar a nota tira a escolha dela")
    func deletingTheNoteDropsTheChoice() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Dobra apagada")
        let (session, note) = try await makeSession(library, route: route)
        session.setFoldsParagraphs(false, for: note)
        #expect(session.foldOverrides == [note: false])

        session.delete(note)
        #expect(session.foldOverrides.isEmpty)
        #expect(session.workspace.foldOverrides.isEmpty)
        await session.handleWindowWillClose()
    }
}
