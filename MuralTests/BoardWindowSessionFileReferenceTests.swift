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

    /// Arquivo real em `URL.cachesDirectory` com marcador de verdade: o caminho guardado não é o que resolve.
    private func makeBookmarkedFile(named name: String) throws -> (directory: URL, file: URL, info: FileReferenceInfo) {
        let directory = URL.cachesDirectory.appendingPathComponent("MuralRefsBookmark-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(name)
        try Data("oi".utf8).write(to: file)
        let bookmark = try file.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess], includingResourceValuesForKeys: nil, relativeTo: nil)
        let info = FileReferenceInfo(
            displayName: name, byteCount: 2, typeIdentifier: "public.plain-text", bookmark: bookmark, path: file.path)
        return (directory, file, info)
    }

    @Test("Com marcador real: presente, ausente e presente de novo")
    func bookmarkRoundTrip() async throws {
        let (directory, file, info) = try makeBookmarkedFile(named: "volta.txt")
        let library = FileManager.default.temporaryDirectory.appendingPathComponent("MuralRefsLib-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: library)
        }
        let session = try await makeSession(library)
        let model = try #require(session.model)
        let id = try #require(model.addFileReferences([info]).first?.id)

        await session.refreshFileReferences()
        #expect(model.item(id: id)?.fileReference?.isMissing == false)

        let kept = try Data(contentsOf: file)
        try FileManager.default.removeItem(at: file)
        await session.refreshFileReferences()
        #expect(model.item(id: id)?.fileReference?.isMissing == true)

        try kept.write(to: file)
        await session.refreshFileReferences()
        #expect(model.item(id: id)?.fileReference?.isMissing == false)
    }

    @Test("Renomear o arquivo: nome e título acompanham")
    func renameFollows() async throws {
        let (directory, file, info) = try makeBookmarkedFile(named: "antes.txt")
        let library = FileManager.default.temporaryDirectory.appendingPathComponent("MuralRefsLib-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.removeItem(at: library)
        }
        let session = try await makeSession(library)
        let model = try #require(session.model)
        let id = try #require(model.addFileReferences([info]).first?.id)

        try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent("depois.txt"))
        await session.refreshFileReferences()
        #expect(model.item(id: id)?.fileReference?.displayName == "depois.txt")
        #expect(model.item(id: id)?.title == "depois.txt")
        #expect(model.item(id: id)?.fileReference?.isMissing == false)
    }

    @Test("Mural só leitura: marca ausente (estado local) e não muda nome nem tamanho")
    func readOnlyMarksMissing() async throws {
        let library = FileManager.default.temporaryDirectory.appendingPathComponent("MuralRefsLib-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: library) }
        let session = try await makeSession(library)
        let model = try #require(session.model)
        let info = FileReferenceInfo(displayName: "x.txt", byteCount: 2, path: "/tmp/mural-nao-existe/x.txt")
        let id = try #require(model.addFileReferences([info]).first?.id)

        model.isReadOnly = true
        #expect(model.markFileReferenceMissing(itemID: id))
        #expect(model.item(id: id)?.fileReference?.isMissing == true)

        var renamed = info
        renamed.displayName = "outro.txt"
        renamed.byteCount = 99
        renamed.isMissing = false
        #expect(model.refreshFileReference(itemID: id, with: renamed))
        let after = try #require(model.item(id: id)?.fileReference)
        #expect(after.displayName == "x.txt")
        #expect(after.byteCount == 2)
        #expect(!after.isMissing)
    }
}
