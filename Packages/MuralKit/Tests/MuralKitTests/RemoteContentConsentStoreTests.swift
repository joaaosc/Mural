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

    @Test("Arquivo que não decodifica vai para o lado e a lista recomeça fechada: todo mural bloqueado e importado, mas a permissão dura")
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

        // O arquivo quebrado fica guardado ao lado, com os mesmos bytes.
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let aside = try #require(names.first { $0.hasPrefix("RemoteContent.corrupt-") && $0.hasSuffix(".json") })
        #expect(try Data(contentsOf: directory.appendingPathComponent(aside)) == broken)

        store.block(other)
        store.allow(id)
        #expect(!store.isBlocked(id) && store.isBlocked(other))

        // Na abertura seguinte: a permissão continua, o resto continua fechado e tudo segue contando como importado.
        let reopened = RemoteContentConsentStore(directory: directory)
        #expect(!reopened.isBlocked(id) && reopened.isImported(id))
        #expect(reopened.isBlocked(other) && reopened.isImported(other))
        #expect(reopened.isBlocked(BoardID()) && reopened.isImported(BoardID()))
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 2, "a recuperação não se repete")
    }

    @Test("Recuperado sem nenhuma mudança na sessão: a marca já está no disco e a abertura seguinte continua fechada")
    func recoveryIsPersistedImmediately() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try Data("{".utf8).write(to: directory.appendingPathComponent(RemoteContentConsentStore.fileName))
        _ = RemoteContentConsentStore(directory: directory)
        let reopened = RemoteContentConsentStore(directory: directory)
        #expect(reopened.isBlocked(BoardID()) && reopened.isImported(BoardID()))
    }

    @Test("Fora da recuperação o arquivo não ganha as chaves novas")
    func normalFileKeepsItsShape() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var store = RemoteContentConsentStore(directory: directory)
        store.block(BoardID())
        let object = try JSONSerialization.jsonObject(
            with: Data(contentsOf: directory.appendingPathComponent(RemoteContentConsentStore.fileName)))
        let keys = (object as? [String: Any]).map { Set($0.keys) } ?? []
        #expect(keys == ["blocked", "imported"])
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
        var legacy = RemoteContentConsentStore(directory: directory)
        #expect(legacy.isBlocked(other) && legacy.isImported(other))
        legacy.allow(other)
        let reopened = RemoteContentConsentStore(directory: directory)
        #expect(!reopened.isBlocked(other) && reopened.isImported(other))
    }

    @Test("blockStrictly propaga erro de gravação e mantém o estado em memória intacto")
    func strictBlockThrowsAndRollsBackOnFailure() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var store = RemoteContentConsentStore(directory: directory)
        let allowed = BoardID()
        try store.blockStrictly(allowed)
        #expect(store.isBlocked(allowed) && store.isImported(allowed))

        // Pasta somente leitura: a gravação atômica falha e o novo id não fica marcado pela metade.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        let rejected = BoardID()
        #expect(throws: (any Error).self) {
            try store.blockStrictly(rejected)
        }
        #expect(!store.isBlocked(rejected) && !store.isImported(rejected))
        #expect(store.isBlocked(allowed))
    }

    @Test("blockStrictly recusa gravar quando o arquivo original está ilegível")
    func strictBlockFailsWhenUnreadable() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(RemoteContentConsentStore.fileName)
        var initial = RemoteContentConsentStore(directory: directory)
        initial.block(BoardID())
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }

        var unreadable = RemoteContentConsentStore(directory: directory)
        #expect(throws: CocoaError.self) {
            try unreadable.blockStrictly(BoardID())
        }
    }
}
