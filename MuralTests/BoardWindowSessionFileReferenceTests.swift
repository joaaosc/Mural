import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Conferir referências a arquivo numa sessão", .serialized)
@MainActor
struct BoardWindowSessionFileReferenceTests {
    private func makeSession(_ directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Refs")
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

    @Test("Arquivo presente continua; apagado vira não encontrado; sem mudança não grava de novo")
    func refresh() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralRefs-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("alvo.txt")
        try Data("oi".utf8).write(to: target)
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        // Sem marcador: a conferência cai no caminho guardado.
        let info = FileReferenceInfo(displayName: "alvo.txt", byteCount: 2, typeIdentifier: "public.plain-text", path: target.path)
        let id = try #require(model.addFileReferences([info]).first?.id)

        await session.refreshFileReferences()
        #expect(model.item(id: id)?.fileReference?.isMissing == false)
        let revision = model.boardRevision

        await session.refreshFileReferences()
        #expect(model.boardRevision == revision)

        try FileManager.default.removeItem(at: target)
        await session.refreshFileReferences()
        #expect(model.item(id: id)?.fileReference?.isMissing == true)
        #expect(model.boardRevision > revision)
    }
}
