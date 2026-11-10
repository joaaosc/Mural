import CoreGraphics
import Foundation
import MuralKit
import MuralSearch
import Testing

@testable import Mural

/// Abrir um resultado que veio do TEXTO de uma nota: a página da nota abre e deixa o pedido da busca interna (o termo).
@Suite("Resultado do texto de uma nota")
@MainActor
struct SearchNoteRevealTests {
    private func makeLibrary(with board: Board) async throws -> (BoardLibrary, BoardRoute, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SearchNote-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Vendas")
        var snapshot = try #require(try await library.open(route))
        snapshot.board = board
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)
        return (library, route, directory)
    }

    /// Faz o papel do canvas na tela (como em `SearchRevealTests`).
    private func finishRestoration(_ session: BoardWindowSession) {
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let reached = CanvasScrollMetrics(
            contentOffset: session.zoom.scrollRequest?.point ?? .zero,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
    }

    @Test("Abrir o achado do texto de uma nota abre a página dela e publica o termo da busca interna")
    func openingANoteHitPublishesTheInternalSearch() async throws {
        let folder = BoardItem(kind: .folder, title: "Clientes")
        let note = BoardItem(kind: .text, title: "Ata", parentID: folder.id, text: "Reunião com a Acme na terça. Fechar o contrato.")
        let (library, _, directory) = try await makeLibrary(with: Board(items: [folder, note]))
        defer { try? FileManager.default.removeItem(at: directory) }
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        let search = LibrarySearchModel(library: library)
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)
        search.query = "acme"
        for _ in 0..<100 where search.results == nil { try await Task.sleep(for: .milliseconds(50)) }
        let hit = try #require(search.results?.groups.first?.hits.first)
        #expect(hit.field == .text)
        #expect(LibrarySearchModel.noteSearch(for: hit) == "Acme")

        search.open(hit, tabs: tabs)
        let session = try #require(tabs.selected?.session)
        for _ in 0..<100 where session.restorationPhase != .awaitingLayout { try await Task.sleep(for: .milliseconds(20)) }
        #expect(search.pendingNoteSearch == nil)
        finishRestoration(session)
        for _ in 0..<100 where search.pendingNoteSearch == nil { try await Task.sleep(for: .milliseconds(20)) }

        let request = try #require(search.pendingNoteSearch)
        #expect(request.itemID == note.id)
        #expect(request.term == "Acme")
        #expect(session.path == [.collection(folder.id), .item(note.id)])
        #expect(search.pendingPDFSearch == nil)
        search.consumeNoteSearch(request.id &+ 1)
        #expect(search.pendingNoteSearch == request)
        search.consumeNoteSearch(request.id)
        #expect(search.pendingNoteSearch == nil)
        await tabs.closeAll()
    }

    @Test("Achado só no título da nota não leva a busca para a página")
    func titleHitDoesNotLaunchTheNoteSearch() async throws {
        let note = BoardItem(kind: .text, title: "Ata", text: "Reunião com a Acme")
        let (library, _, directory) = try await makeLibrary(with: Board(items: [note]))
        defer { try? FileManager.default.removeItem(at: directory) }
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        let search = LibrarySearchModel(library: library)
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)
        search.query = "ata"
        for _ in 0..<100 where search.results == nil { try await Task.sleep(for: .milliseconds(50)) }
        let hit = try #require(search.results?.groups.first?.hits.first)
        #expect(LibrarySearchModel.noteSearch(for: hit) == nil)
        await tabs.closeAll()
    }
}
