import Foundation
import Testing

@testable import MuralKit

@Suite("Permissão de conteúdo da internet")
struct RemoteContentConsentStoreTests {
    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RemoteContent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Sem arquivo, nada está bloqueado")
    func startsEmpty() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(!RemoteContentConsentStore(directory: directory).isBlocked(BoardID()))
    }

    @Test("block, allow e forget mudam o estado e persistem")
    func roundTrip() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = BoardID()
        let second = BoardID()
        var store = RemoteContentConsentStore(directory: directory)
        store.block(first)
        store.block(second)
        #expect(store.isBlocked(first))

        var reloaded = RemoteContentConsentStore(directory: directory)
        #expect(reloaded.isBlocked(first) && reloaded.isBlocked(second))
        reloaded.allow(first)
        reloaded.forget(second)
        #expect(!reloaded.isBlocked(first) && !reloaded.isBlocked(second))

        let final = RemoteContentConsentStore(directory: directory)
        #expect(!final.isBlocked(first) && !final.isBlocked(second))
    }

    @Test("Arquivo ilegível falha fechado: todo mural bloqueado e importado, permissão só na sessão, nada regravado")
    func corruptedFile() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(RemoteContentConsentStore.fileName)
        let broken = Data("isto não é JSON".utf8)
        try broken.write(to: file)
        var store = RemoteContentConsentStore(directory: directory)
        let id = BoardID()
        let other = BoardID()
        #expect(store.isBlocked(id) && store.isImported(id))
        store.block(other)
        store.allow(id)
        #expect(!store.isBlocked(id) && store.isBlocked(other))
        #expect(try Data(contentsOf: file) == broken)
        #expect(RemoteContentConsentStore(directory: directory).isBlocked(id))
    }

    @Test("Arquivo que existe mas não abre também falha fechado")
    func unreadableFile() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(RemoteContentConsentStore.fileName)
        var original = RemoteContentConsentStore(directory: directory)
        original.block(BoardID())
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }
        #expect(RemoteContentConsentStore(directory: directory).isBlocked(BoardID()))
    }

    @Test("Pasta que ainda não existe é criada na primeira gravação")
    func createsDirectory() throws {
        let parent = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: parent) }
        let directory = parent.appendingPathComponent("nova", isDirectory: true)
        var store = RemoteContentConsentStore(directory: directory)
        let id = BoardID()
        store.block(id)
        #expect(RemoteContentConsentStore(directory: directory).isBlocked(id))
    }

    @Test("Permitir ou esquecer um mural desconhecido não grava arquivo")
    func unknownBoardDoesNotWrite() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var store = RemoteContentConsentStore(directory: directory)
        store.allow(BoardID())
        store.forget(BoardID())
        #expect(!FileManager.default.fileExists(atPath: directory.appendingPathComponent(RemoteContentConsentStore.fileName).path))
    }

    @Test("Importado continua importado depois de allow; forget limpa os dois; arquivo antigo sem a chave lê")
    func importedSurvivesAllow() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let id = BoardID()
        var store = RemoteContentConsentStore(directory: directory)
        #expect(!store.isImported(id))
        store.block(id)
        store.allow(id)
        var reloaded = RemoteContentConsentStore(directory: directory)
        #expect(!reloaded.isBlocked(id) && reloaded.isImported(id))
        reloaded.forget(id)
        let final = RemoteContentConsentStore(directory: directory)
        #expect(!final.isBlocked(id) && !final.isImported(id))

        let other = BoardID()
        // O formato do app já publicado: só a chave `blocked`.
        let old = try JSONEncoder().encode(["blocked": [other]])
        try old.write(to: directory.appendingPathComponent(RemoteContentConsentStore.fileName))
        let legacy = RemoteContentConsentStore(directory: directory)
        #expect(legacy.isBlocked(other) && !legacy.isImported(other))
    }
}
