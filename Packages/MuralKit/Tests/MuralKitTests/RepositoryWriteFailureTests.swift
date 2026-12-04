import Foundation
import Testing

@testable import MuralKit

/// Gravação numa pasta sem permissão de escrita deixa o mural anterior intacto. Cobre a falha ANTES da gravação, com a pasta
/// travada; a falha no meio da transação é dos testes de `BoardRepositoryFaultInjection`.
@Suite("Gravação que falha no repositório")
struct RepositoryWriteFailureTests {
    @Test("Pasta sem escrita: salvar a versão 2 falha e a versão 1 continua, sem sobras")
    func readOnlyLibraryKeepsPreviousBoard() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralReadOnly-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = BoardID()
        let repository = BoardRepository(rootDirectory: root)
        let first = Board(items: [BoardItem(kind: .sticky, title: "versão 1")])
        try await repository.save(
            id: id, board: first, workspace: .default, manifest: BoardManifest(id: id, name: "Mural", contentRevision: 1))
        // A pasta raiz é a das "Boards": o pacote do mural mora direto nela.
        let locked = [root, await repository.packageURL(for: id)]
        defer {
            for url in locked { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
            try? FileManager.default.removeItem(at: root)
        }
        for url in locked { try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: url.path) }

        await #expect {
            try await repository.save(
                id: id, board: Board(items: [BoardItem(kind: .sticky, title: "versão 2")]), workspace: .default,
                manifest: BoardManifest(id: id, name: "Mural", contentRevision: 2))
        } throws: { error in
            #expect(ErrorMessage.message(for: error) == "O Buvard não tem permissão para acessar este arquivo.")
            return error is BoardRepositoryError
        }

        for url in locked { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path) }
        let reloaded = try #require(try await BoardRepository(rootDirectory: root).load(id))
        #expect(reloaded.snapshot.board == first)
        #expect(reloaded.snapshot.manifest.contentRevision == 1)
        let names = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .map(\.lastPathComponent)
        #expect(!names.contains { $0.contains(".mural-staging-") || $0.contains(".mural-backup-") || $0.contains(".backup-") })
    }
}
