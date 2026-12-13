import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Motivo de colar e soltar parados")
@MainActor
struct EditRefusalMessageTests {
    private func makeSession() async throws -> (BoardWindowSession, URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralRefusal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: url)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Motivo"), registry: BoardSessionRegistry(library: library))
        await session.load()
        return (session, url)
    }

    @Test("Mural editável não tem motivo de recusa")
    func editableHasNoMessage() async throws {
        let (session, url) = try await makeSession()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(session.editRefusalMessage == nil)
    }

    #if DEBUG
    @Test("Aguardando o iCloud e somente leitura dão motivos diferentes")
    func awaitingAndReadOnlyDiffer() async throws {
        let (session, url) = try await makeSession()
        defer { try? FileManager.default.removeItem(at: url) }

        session.setAwaitingCloud(true)
        let awaiting = try #require(session.editRefusalMessage)
        #expect(awaiting.contains("iCloud"))

        session.setAwaitingCloud(false)
        session.model?.isReadOnly = true
        let readOnly = try #require(session.editRefusalMessage)
        #expect(readOnly.contains("somente leitura"))
        #expect(readOnly != awaiting)
    }
    #endif
}
