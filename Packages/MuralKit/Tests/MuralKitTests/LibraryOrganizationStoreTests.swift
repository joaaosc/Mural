import Foundation
import Testing

@testable import MuralKit

@Suite("Armazenamento do índice de favoritos e pastas")
struct LibraryOrganizationStoreTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralOrganization-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func sample() -> LibraryOrganization {
        let (made, folder) = LibraryOrganization.empty.settingFavorite(BoardID(), true)
            .addingFolder(named: "Pasta", color: .green)
        return made.moving(BoardID(), to: folder.id)
    }

    @Test("Ausente vale como vazio; grava e relê")
    func saveAndLoad() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryOrganizationStore(rootDirectory: directory)
        #expect(await store.load() == .empty)
        let value = sample()
        try await store.save(value)
        #expect(await LibraryOrganizationStore(rootDirectory: directory).load() == value)
    }

    @Test("Gravar duas vezes o mesmo valor dá os mesmos bytes")
    func stableBytes() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryOrganizationStore(rootDirectory: directory)
        let value = sample()
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        try await store.save(value)
        let first = try Data(contentsOf: url)
        try await store.save(value)
        #expect(try Data(contentsOf: url) == first)
    }

    @Test("Arquivo corrompido: vazio, sem lançar, e o arquivo quebrado fica ao lado")
    func corrupted() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        try Data("isto não é json".utf8).write(to: url)
        let store = LibraryOrganizationStore(rootDirectory: directory)
        #expect(await store.load() == .empty)
        #expect(await !store.isReadOnly)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.filter { $0.hasPrefix("Organization.corrupt-") && $0.hasSuffix(".json") }.count == 1)
        try await store.save(sample())
        #expect(await store.load() != .empty)
    }

    @Test("Versão futura: vazio, somente leitura, e save não altera o arquivo")
    func futureVersion() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let future = Data(#"{"schemaVersion":99,"novidade":[1,2]}"#.utf8)
        try future.write(to: url)
        let store = LibraryOrganizationStore(rootDirectory: directory)
        #expect(await store.load() == .empty)
        #expect(await store.isReadOnly)
        try await store.save(sample())
        #expect(try Data(contentsOf: url) == future)
    }

    @Test("Arquivo que existe mas não abre: somente leitura, e save não apaga o arquivo bom")
    func unreadableFile() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let good = sample()
        try await LibraryOrganizationStore(rootDirectory: directory).save(good)
        let bytes = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path) }
        let store = LibraryOrganizationStore(rootDirectory: directory)
        #expect(await store.load() == .empty)
        #expect(await store.isReadOnly)
        try await store.save(.empty)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        #expect(try Data(contentsOf: url) == bytes)
        #expect(await LibraryOrganizationStore(rootDirectory: directory).load() == good)
    }

    @Test("Organization.json na raiz não interfere na listagem de murais")
    func doesNotAffectListing() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory, discardPackage: { try FileManager.default.removeItem(at: $0) })
        _ = try await library.createNamedBoard("Um")
        let before = try await library.listSavedReport()
        try await LibraryOrganizationStore(rootDirectory: library.rootDirectory).save(sample())
        let after = try await library.listSavedReport()
        #expect(after == before)
        #expect(after.entries.count == 1)
        #expect(after.unreadable.isEmpty)
    }
}
