import Foundation
import Testing

@testable import MuralKit

/// Excluir mural: o salvo vai para o descarte (o Lixo, no app), o rascunho é descartado, e uma rota que
/// não existe ou um descarte que falha não mexem em nada.
@Suite("Excluir mural")
struct BoardDeletionTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            "MuralDeletion-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Mural salvo excluído sai da lista e da abertura; o pacote vai para o descarte e o vizinho fica")
    func savedBoardGoesToDiscard() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let trash = directory.appendingPathComponent("Lixo", isDirectory: true)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let discarded = DiscardLog()
        let library = BoardLibrary(
            rootDirectory: directory,
            discardPackage: { url in
                discarded.append(url)
                try FileManager.default.moveItem(at: url, to: trash.appendingPathComponent(url.lastPathComponent))
            })
        let doomed = try await library.createNamedBoard("Excluir")
        let kept = try await library.createNamedBoard("Manter")

        try await library.deleteBoard(doomed)

        let names = try await library.listSaved().map(\.manifest.name)
        #expect(names == ["Manter"])
        await #expect(throws: BoardLibraryError.self) { _ = try await library.open(doomed) }
        #expect(try await library.open(kept)?.manifest.name == "Manter")
        #expect(discarded.urls.count == 1)
        #expect(discarded.urls.first?.pathExtension == "mural", "o descarte recebe o pacote inteiro")
    }

    @Test("Excluir o rascunho de exemplo o descarta, como Descartar rascunho")
    func draftIsDiscarded() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory, discardPackage: { _ in Issue.record("rascunho não vai para o Lixo") })
        let state = try await library.bootstrap()

        try await library.deleteBoard(.welcomeDraft(state.stableWelcomeID))

        #expect(try await library.lifecycleState()?.lifecycle == .discarded)
        #expect(try await library.list().isEmpty)
    }

    @Test("Rota que não existe e a rota da biblioteca são recusadas sem descartar nada")
    func unavailableRoutesAreRefused() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory, discardPackage: { _ in Issue.record("nada a descartar") })
        _ = try await library.bootstrap()

        await #expect(throws: BoardLibraryError.unavailableRoute(.library)) { try await library.deleteBoard(.library) }
        let missing = BoardRoute.saved(BoardID())
        await #expect(throws: BoardLibraryError.unavailableRoute(missing)) { try await library.deleteBoard(missing) }
        let stale = BoardRoute.welcomeDraft(BoardID())
        await #expect(throws: BoardLibraryError.unavailableRoute(stale)) { try await library.deleteBoard(stale) }
    }

    @Test("Se o descarte falha, o mural continua na lista e abre")
    func failedDiscardKeepsBoard() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(
            rootDirectory: directory, discardPackage: { _ in throw CocoaError(.fileWriteNoPermission) })
        let route = try await library.createNamedBoard("Teimoso")

        await #expect(throws: BoardLibraryError.self) { try await library.deleteBoard(route) }

        #expect(try await library.listSaved().map(\.manifest.name) == ["Teimoso"])
        #expect(try await library.open(route)?.manifest.name == "Teimoso")
    }

    @Test("Excluir o mural salvo a partir do rascunho de exemplo não esconde os outros nem impede criar, mesmo reaberto")
    func deletingPromotedDraftKeepsLibrary() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let discard: @Sendable (URL) throws -> Void = { try FileManager.default.removeItem(at: $0) }
        let library = BoardLibrary(rootDirectory: directory, discardPackage: discard)
        _ = try await library.createNamedBoard("Outro mural")
        let promoted = try await library.promoteWelcomeDraft(name: "Primeiro")

        try await library.deleteBoard(promoted)

        let listing = try await library.listReport()
        #expect(listing.entries.map(\.manifest.name) == ["Outro mural"])
        #expect(listing.unreadable.isEmpty, "o mural excluído não vira ilegível")
        let created = try await library.createNamedBoard("Novo")
        #expect(try await library.open(created)?.manifest.name == "Novo")
        let reopened = BoardLibrary(rootDirectory: directory, discardPackage: discard)
        #expect(try await reopened.listReport().entries.map(\.manifest.name) == ["Novo", "Outro mural"])
        _ = try await reopened.createNamedBoard("Depois de reabrir")
        #expect(try await reopened.lifecycleState()?.lifecycle == .discarded)
    }

    @Test("Biblioteca que já ficou presa ao mural promovido apagado volta ao abrir, sem passar pela exclusão")
    func libraryStuckOnMissingPromotedBoardRecovers() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory, discardPackage: { _ in })
        _ = try await library.createNamedBoard("Outro mural")
        let promoted = try await library.promoteWelcomeDraft(name: "Primeiro")
        guard case .saved(let id) = promoted else { throw CocoaError(.fileReadUnknown) }
        // Como uma build anterior deixa a biblioteca: o estado aponta para um pacote que não existe mais.
        try FileManager.default.removeItem(at: try await library.repository(for: promoted).packageURL(for: id))

        let reopened = BoardLibrary(rootDirectory: directory, discardPackage: { _ in })
        #expect(try await reopened.listReport().entries.map(\.manifest.name) == ["Outro mural"])
        _ = try await reopened.createNamedBoard("Novo")
        #expect(try await reopened.lifecycleState()?.lifecycle == .discarded)
    }
}

/// Endereços recebidos pelo descarte (chamado fora do ator de teste).
private final class DiscardLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [URL] = []

    func append(_ url: URL) {
        lock.withLock { stored.append(url) }
    }

    var urls: [URL] {
        lock.withLock { stored }
    }
}
