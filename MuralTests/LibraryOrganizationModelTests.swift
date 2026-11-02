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

    @Test("A cor da pasta nova é a primeira da sequência que nenhuma pasta usa, mesmo depois de apagar uma do meio")
    func nextFolderColorSkipsUsedColors() {
        func folders(_ colors: [TagColor]) -> [BoardFolder] { colors.map { BoardFolder(name: "P", color: $0) } }
        #expect(LibraryOrganizationModel.nextFolderColor(after: []) == .blue)
        #expect(LibraryOrganizationModel.nextFolderColor(after: folders([.blue])) == .green)
        // Sobraram azul e laranja (a verde foi apagada): a próxima é a verde, e não a roxa, que repetiria a laranja.
        #expect(LibraryOrganizationModel.nextFolderColor(after: folders([.blue, .orange])) == .green)
        #expect(LibraryOrganizationModel.nextFolderColor(after: folders([.blue, .green, .purple])) == .orange)
        // Todas em uso: recomeça a sequência.
        let all: [TagColor] = [.blue, .green, .orange, .purple, .yellow, .gray, .red]
        #expect(LibraryOrganizationModel.nextFolderColor(after: folders(all)) == .blue)
    }
}
