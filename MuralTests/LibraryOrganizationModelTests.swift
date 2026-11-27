import Foundation
import MuralKit
import Testing

@testable import Mural

/// O modelo do app em volta do índice de favoritos e pastas: mudança na memória, `revision` e gravação em disco.
@Suite("Modelo de favoritos e pastas")
@MainActor
struct LibraryOrganizationModelTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralOrganizationModel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("O aviso de somente leitura aparece só depois da leitura, e só com o índice de uma versão futura")
    func readOnlyNoticeFollowsTheLoadedIndex() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let healthy = LibraryOrganizationModel(directory: directory)
        await healthy.load()
        #expect(!healthy.showsReadOnlyNotice)

        let future = try root()
        defer { try? FileManager.default.removeItem(at: future) }
        try Data(#"{"schemaVersion": 9999}"#.utf8).write(to: future.appending(path: LibraryOrganizationStore.fileName))
        let model = LibraryOrganizationModel(directory: future)
        await model.load()
        #expect(model.isReadOnly)
        #expect(model.showsReadOnlyNotice)
    }

    @Test("Recomeçar: guarda o arquivo ao lado, some o aviso e a lista volta a aceitar pastas e favoritos")
    func startOverMakesTheIndexWritableAgain() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let future = Data(#"{"schemaVersion": 9999}"#.utf8)
        try future.write(to: directory.appending(path: LibraryOrganizationStore.fileName))
        let model = LibraryOrganizationModel(directory: directory)
        await model.load()
        #expect(model.showsReadOnlyNotice)
        let board = BoardID()
        await model.setFavorite(board, true)
        #expect(try Data(contentsOf: directory.appending(path: LibraryOrganizationStore.fileName)) == future, "somente leitura não grava")

        await model.startOver()

        #expect(!model.isReadOnly)
        #expect(!model.showsReadOnlyNotice)
        #expect(!model.startOverFailed)
        #expect(!model.isFavorite(board), "o que foi montado sobre o índice vazio, sem gravar, não vira a nova lista")
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        let aside = try #require(names.first { $0.hasPrefix("Organization.unreadable-") })
        #expect(try Data(contentsOf: directory.appending(path: aside)) == future)
        let folder = await model.createFolder(named: "Obra")
        await model.setFavorite(board, true)
        let saved = await LibraryOrganizationStore(rootDirectory: directory).load()
        #expect(saved.favorites == [board])
        #expect(saved.folder(withID: folder.id)?.name == "Obra")
    }

    @Test("Recomeçar que falha ao guardar o arquivo: segue somente leitura, avisa e não mexe no arquivo")
    func startOverFailureKeepsTheNotice() async throws {
        let directory = try root()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let url = directory.appending(path: LibraryOrganizationStore.fileName)
        let future = Data(#"{"schemaVersion": 9999}"#.utf8)
        try future.write(to: url)
        let model = LibraryOrganizationModel(directory: directory)
        await model.load()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)

        await model.startOver()

        #expect(model.isReadOnly)
        #expect(model.showsReadOnlyNotice)
        #expect(model.startOverFailed)
        #expect(try Data(contentsOf: url) == future)
    }

    @Test("Falha ao gravar: o aviso aparece, a memória fica certa e a próxima mudança que grava apaga o aviso")
    func saveFailureShowsTheNoticeAndKeepsMemory() async throws {
        let directory = try root()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let model = LibraryOrganizationModel(directory: directory)
        await model.load()
        let board = BoardID()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)

        await model.setFavorite(board, true)

        #expect(model.showsReadOnlyNotice)
        #expect(!model.isReadOnly, "o arquivo abriu; o que falhou foi a gravação")
        #expect(model.isFavorite(board))

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        await model.toggleFavorite(board)
        await model.toggleFavorite(board)

        #expect(!model.showsReadOnlyNotice)
        let saved = await LibraryOrganizationStore(rootDirectory: directory).load()
        #expect(saved.favorites == [board])
    }

    @Test("O aviso falado da falha de gravação sai uma vez por falha, não a cada gravação que falha")
    func saveFailureIsAnnouncedOncePerFailure() async throws {
        let directory = try root()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
            try? FileManager.default.removeItem(at: directory)
        }
        let model = LibraryOrganizationModel(directory: directory)
        var spoken = 0
        model.announce = { _ in spoken += 1 }
        await model.load()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)

        await model.setFavorite(BoardID(), true)
        await model.setFavorite(BoardID(), true)
        await waitUntil("a falha aparece no aviso") { model.showsReadOnlyNotice }
        #expect(spoken == 1, "duas gravações que falham em seguida falam uma vez só")

        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        await model.setFavorite(BoardID(), true)
        await waitUntil("a gravação que funciona apaga o aviso") { !model.showsReadOnlyNotice }

        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        await model.setFavorite(BoardID(), true)
        await waitUntil("a nova falha volta ao aviso") { model.showsReadOnlyNotice }
        #expect(spoken == 2, "uma falha nova depois de uma gravação boa fala de novo")
    }

    @Test("Favoritar sobe a revisão e grava no disco")
    func favoriteBumpsRevisionAndSaves() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = LibraryOrganizationModel(directory: directory)
        await model.load()
        let board = BoardID()
        let before = model.revision

        await model.setFavorite(board, true)

        #expect(model.isFavorite(board))
        #expect(model.revision > before)
        let reloaded = await LibraryOrganizationStore(rootDirectory: directory).load()
        #expect(reloaded.favorites == [board])

        let afterSave = model.revision
        await model.setFavorite(board, true)
        #expect(model.revision == afterSave, "sem mudança real, nada é regravado")
        await model.toggleFavorite(board)
        #expect(!model.isFavorite(board))
    }

    @Test("Pastas: criar, mover, renomear e apagar")
    func folderLifecycle() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = LibraryOrganizationModel(directory: directory)
        let board = BoardID()
        let folder = await model.createFolder(named: " Obra ", color: .orange)
        await model.move(board: board, to: folder.id)
        #expect(model.folder(of: board)?.name == "Obra")
        await model.renameFolder(folder.id, to: "Casa")
        await model.recolorFolder(folder.id, to: .blue)
        #expect(model.folder(of: board)?.name == "Casa")
        #expect(model.folder(of: board)?.color == .blue)
        await model.deleteFolder(folder.id)
        #expect(model.folder(of: board) == nil)
        await model.setSection("folders", collapsed: true)
        #expect(model.organization.isCollapsed("folders"))
    }

    @Test("forget tira o mural dos favoritos e das pastas")
    func forgetRemovesEverywhere() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = LibraryOrganizationModel(directory: directory)
        let doomed = BoardID()
        let kept = BoardID()
        let folder = await model.createFolder(named: "P", color: .red)
        for board in [doomed, kept] {
            await model.setFavorite(board, true)
            await model.move(board: board, to: folder.id)
        }

        await model.forget(doomed)

        #expect(!model.isFavorite(doomed))
        #expect(model.folder(of: doomed) == nil)
        #expect(model.isFavorite(kept))
        #expect(model.folder(of: kept)?.id == folder.id)
        let reloaded = await LibraryOrganizationStore(rootDirectory: directory).load()
        #expect(reloaded.favorites == [kept])
    }

    @Test("prune tira ids mortos e mantém pastas")
    func pruneKeepsFolders() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = LibraryOrganizationModel(directory: directory)
        let alive = BoardID()
        let dead = BoardID()
        let folder = await model.createFolder(named: "P", color: .green)
        await model.setFavorite(alive, true)
        await model.setFavorite(dead, true)
        await model.move(board: dead, to: folder.id)

        await model.prune(keeping: [alive])

        #expect(model.organization.favorites == [alive])
        #expect(model.organization.folders.count == 1)
        #expect(model.organization.folders[0].boardIDs.isEmpty)
    }

    @Test("Uma nova instância lê o que a anterior gravou")
    func reloadsFromDisk() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = BoardID()
        await LibraryOrganizationModel(directory: directory).setFavorite(board, true)
        let second = LibraryOrganizationModel(directory: directory)
        await second.load()
        #expect(second.isFavorite(board))
    }

    @Test("Pasta nova nasce automática e sem ícone; criar com ícone, editar tudo de uma vez e recolorir para nil grava no disco")
    func folderAppearance() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = LibraryOrganizationModel(directory: directory)
        let plain = await model.createFolder(named: "Comum")
        #expect(plain.color == nil && plain.icon == nil)
        let styled = await model.createFolder(named: "Estilo", color: .red, icon: .symbol("star.fill"))
        #expect(model.organization.folder(withID: styled.id)?.icon == .symbol("star.fill"))

        await model.editFolder(styled.id, name: " Novo ", color: .green, icon: BoardFolderIcon(emoji: "🎓"))
        let edited = try #require(model.organization.folder(withID: styled.id))
        #expect(edited.name == "Novo" && edited.color == .green && edited.icon == .emoji("🎓"))

        await model.recolorFolder(styled.id, to: nil)
        #expect(model.organization.folder(withID: styled.id)?.color == nil)
        let reloaded = await LibraryOrganizationStore(rootDirectory: directory).load()
        #expect(reloaded.folder(withID: styled.id) == model.organization.folder(withID: styled.id))
        #expect(reloaded.folders.count == 2)
    }

    @Test("Somente leitura porque o arquivo não abria: a releitura ao voltar ao app adota o arquivo, sem gravar por cima dele antes")
    func readOnlyIsRetriedWhenTheFileOpensAgain() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let board = BoardID()
        let store = LibraryOrganizationStore(rootDirectory: directory)
        try await store.save(LibraryOrganization.empty.settingFavorite(board, true))
        let file = directory.appendingPathComponent(LibraryOrganizationStore.fileName)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path) }

        let model = LibraryOrganizationModel(directory: directory)
        await model.load()
        #expect(model.isReadOnly && !model.isFavorite(board))
        // Ainda sem abrir: a releitura não muda nada.
        await model.reloadIfReadOnly()
        #expect(model.isReadOnly)
        // Mudança feita sobre o índice vazio: só na memória.
        let other = BoardID()
        await model.setFavorite(other, true)

        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let before = model.revision
        await model.reloadIfReadOnly()

        #expect(!model.isReadOnly)
        #expect(model.isFavorite(board) && !model.isFavorite(other))
        #expect(model.revision > before)
        #expect(await LibraryOrganizationStore(rootDirectory: directory).load().favorites == [board])
        // Daqui em diante grava de novo.
        await model.setFavorite(other, true)
        #expect(await LibraryOrganizationStore(rootDirectory: directory).load().favorites == [board, other])
    }
}
