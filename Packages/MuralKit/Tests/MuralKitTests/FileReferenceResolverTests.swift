import Foundation
import Testing

@testable import MuralKit

/// O resolvedor fora da sandbox (os testes do pacote não rodam nela): confere o caminho do marcador e o do arquivo apagado. O
/// acesso de sandbox em si só se observa no app.
@Suite("Resolução da referência a arquivo")
struct FileReferenceResolverTests {
    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MuralResolver-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test("Arquivo que existe é encontrado, com nome, tamanho e caminho relidos e sem o aviso de não encontrado")
    func existingFileIsFound() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Planilha.numbers-velha")
        try Data(repeating: 1, count: 321).write(to: file)
        var reference = try #require(ItemImporter(itemsDirectory: folder).makeFileReference(at: file).fileReference)
        #expect(reference.bookmark != nil)
        // O que estava guardado já não vale: a resolução relê do disco.
        reference.byteCount = 1
        reference.isMissing = true

        guard case .found(let refreshed, _) = FileReferenceResolver.resolve(reference) else {
            Issue.record("o arquivo existe e não foi encontrado")
            return
        }
        #expect(refreshed.path.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() } == file.resolvingSymlinksInPath())
        #expect(refreshed.byteCount == 321)
        #expect(refreshed.displayName.hasPrefix("Planilha"))
        #expect(!refreshed.isMissing)
        #expect(try FileReferenceResolver.withAccess(to: reference) { try Data(contentsOf: $0).count } == 321)
    }

    @Test("Arquivo apagado depois de escolhido não é encontrado, e o acesso não roda")
    func deletedFileIsMissing() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Some.zip")
        try Data([1]).write(to: file)
        let reference = try #require(ItemImporter(itemsDirectory: folder).makeFileReference(at: file).fileReference)
        try FileManager.default.removeItem(at: file)

        #expect(FileReferenceResolver.resolve(reference) == .missing)
        #expect(FileReferenceResolver.resolveBookmarked(reference) == .missing)
        let result = FileReferenceResolver.withAccess(
            to: reference, onRefresh: { _ in Issue.record("Não se renova o marcador de um arquivo ausente") },
            { _ in true })
        #expect(result == nil)
    }

    @Test("Sem marcador, vale só o caminho: inexistente não é encontrado; existente é, sem marcador novo")
    func withoutBookmarkOnlyThePathCounts() throws {
        let missing = FileReferenceInfo(displayName: "x.zip", path: "/nao/existe/x.zip")
        #expect(FileReferenceResolver.resolve(missing) == .missing)
        #expect(FileReferenceResolver.resolve(FileReferenceInfo(displayName: "sem nada")) == .missing)

        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let present = FileReferenceInfo(displayName: "pasta", isDirectory: true, path: folder.path, isMissing: true)
        guard case .found(let refreshed, let isStale) = FileReferenceResolver.resolve(present) else {
            Issue.record("o caminho existe e não foi encontrado")
            return
        }
        #expect(!refreshed.isMissing && refreshed.bookmark == nil && !isStale)
        // Sem marcador não há acesso de sandbox: o caminho confere a existência, mas não abre nada.
        #expect(FileReferenceResolver.withAccess(to: present) { _ in true } == nil)
    }

    @Test("Conferência automática não trata um marcador ilegível como alvo ausente")
    func automaticResolutionWithInvalidBookmarkIsInconclusive() {
        let reference = FileReferenceInfo(displayName: "x.zip", bookmark: Data([0]), path: "/nao/existe/x.zip")
        #expect(FileReferenceResolver.resolveBookmarked(reference) == nil)
    }
}
