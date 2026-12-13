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

    @Test("Arquivo corrompido que não pode ser posto de lado: vazio e somente leitura, e save não troca o arquivo")
    func corruptedThatCannotMoveStaysReadOnly() async throws {
        let directory = try root()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let broken = Data("isto não é json".utf8)
        try broken.write(to: url)
        // Pasta sem permissão de escrita: renomear o arquivo quebrado para o lado falha.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        let store = LibraryOrganizationStore(rootDirectory: directory)
        #expect(await store.load() == .empty)
        #expect(await store.isReadOnly)
        try await store.save(sample())
        #expect(try Data(contentsOf: url) == broken)
    }

    @Test("Uma sessão já aberta preserva favoritos e pastas de uma versão futura")
    func futureVersionAfterLoad() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryOrganizationStore(rootDirectory: directory)
        _ = await store.load()
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let future = Data(#"{"schemaVersion":99,"novidade":[1,2]}"#.utf8)
        try future.write(to: url)
        await #expect(throws: BoardLibraryError.futureSchema(99)) { try await store.save(sample()) }
        #expect(try Data(contentsOf: url) == future)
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

    @Test("Recomeçar: o arquivo de versão futura vai para Organization.unreadable-<data>.json, intacto, e o store volta a gravar")
    func startOverKeepsTheFutureFileAside() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let future = Data(#"{"schemaVersion":99,"novidade":[1,2]}"#.utf8)
        try future.write(to: url)
        let store = LibraryOrganizationStore(rootDirectory: directory)
        _ = await store.load()
        #expect(await store.isReadOnly)

        let aside = try #require(try await store.startOver(now: Date(timeIntervalSince1970: 200 * 86_400)))

        #expect(aside.lastPathComponent.hasPrefix("Organization.unreadable-1970-07-"), "meio de ano: o dia local não depende do fuso")
        #expect(aside.lastPathComponent.hasSuffix(".json"))
        #expect(!aside.lastPathComponent.contains(":"))
        #expect(try Data(contentsOf: aside) == future, "o arquivo guardado é o original, byte a byte")
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(await !store.isReadOnly)
        let value = sample()
        try await store.save(value)
        #expect(await LibraryOrganizationStore(rootDirectory: directory).load() == value)
        #expect(try Data(contentsOf: aside) == future, "gravar o novo não toca no guardado")
    }

    @Test("Recomeçar duas vezes no mesmo instante não sobrescreve o arquivo guardado antes")
    func startOverNeverOverwritesAnEarlierAsideFile() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let instant = Date(timeIntervalSince1970: 86_400)
        var asides: [URL] = []
        for version in [90, 91] {
            try Data(#"{"schemaVersion":\#(version)}"#.utf8).write(to: url)
            let store = LibraryOrganizationStore(rootDirectory: directory)
            _ = await store.load()
            asides.append(try #require(try await store.startOver(now: instant)))
        }
        #expect(Set(asides).count == 2)
        #expect(try String(contentsOf: asides[0], encoding: .utf8).contains("90"))
        #expect(try String(contentsOf: asides[1], encoding: .utf8).contains("91"))
    }

    @Test("Recomeçar com o arquivo ilegível por permissão: guarda ao lado e volta a gravar")
    func startOverWorksForAnUnreadableFile() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let good = sample()
        try await LibraryOrganizationStore(rootDirectory: directory).save(good)
        let bytes = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        let store = LibraryOrganizationStore(rootDirectory: directory)
        _ = await store.load()
        #expect(await store.isReadOnly)

        let aside = try #require(try await store.startOver())
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: aside.path)

        #expect(try Data(contentsOf: aside) == bytes)
        #expect(await !store.isReadOnly)
        try await store.save(.empty)
        #expect(await LibraryOrganizationStore(rootDirectory: directory).load() == .empty)
    }

    @Test("Recomeçar que não consegue mover o arquivo: lança, continua somente leitura e o original fica onde estava")
    func startOverFailureStaysReadOnly() async throws {
        let directory = try root()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let future = Data(#"{"schemaVersion":99}"#.utf8)
        try future.write(to: url)
        let store = LibraryOrganizationStore(rootDirectory: directory)
        _ = await store.load()
        // Pasta sem permissão de escrita: renomear dentro dela falha.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)

        await #expect(throws: (any Error).self) { try await store.startOver() }

        #expect(await store.isReadOnly)
        try await store.save(sample())
        #expect(try Data(contentsOf: url) == future, "somente leitura: o save segue sem efeito")
    }

    @Test("Recomeçar sem estar somente leitura não mexe em nada")
    func startOverIsNoOpWhenWritable() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LibraryOrganizationStore(rootDirectory: directory)
        try await store.save(sample())
        let url = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        let bytes = try Data(contentsOf: url)
        _ = await store.load()
        #expect(try await store.startOver() == nil)
        #expect(try Data(contentsOf: url) == bytes)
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
