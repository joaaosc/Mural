import Foundation
import MuralKit
import MuralSearch
import Testing

@testable import Mural

/// A busca de conteúdo: o índice incremental sobre murais gravados de verdade numa biblioteca temporária.
@Suite("Busca de conteúdo")
@MainActor
struct LibrarySearchModelTests {
    private func makeLibrary() throws -> (BoardLibrary, URL) {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LibrarySearch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(
            rootDirectory: directory, discardPackage: { url in try FileManager.default.removeItem(at: url) })
        return (library, directory)
    }

    /// Cria um mural e grava `board` nele.
    private func makeBoard(_ name: String, board: Board, in library: BoardLibrary) async throws {
        let route = try await library.createNamedBoard(name)
        var snapshot = try #require(try await library.open(route))
        snapshot.board = board
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)
    }

    private func fixture() async throws -> (LibrarySearchModel, MuralTabs, BoardLibrary, URL) {
        let (library, directory) = try makeLibrary()
        let folder = BoardItem(kind: .folder, title: "Clientes")
        let note = BoardItem(
            kind: .text, title: "Ata", parentID: folder.id, text: "Reunião com a Acme", tags: ["urgente"])
        try await makeBoard("Vendas", board: Board(items: [folder, note]), in: library)
        try await makeBoard(
            "Casa", board: Board(items: [BoardItem(kind: .sticky, title: "Lista", tags: ["urgente"])]), in: library)
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        return (LibrarySearchModel(library: library), tabs, library, directory)
    }

    private func waitForResults(_ search: LibrarySearchModel) async throws {
        for _ in 0..<100 where search.results == nil { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test("Achar o texto de um cartão traz a pasta e o nome do mural")
    func findsCardInsideFolder() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)
        #expect(search.phase == .ready)

        search.query = "acme"
        try await waitForResults(search)
        let hits = try #require(search.results).groups.flatMap(\.hits)
        #expect(hits.count == 1)
        #expect(hits.first?.document.path == ["Clientes"])
        #expect(hits.first?.document.boardName == "Vendas")
    }

    @Test("Consulta vazia não tem resultados e as etiquetas vêm contadas")
    func emptyQueryShowsTags() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)
        #expect(search.results == nil)
        #expect(search.tags.first?.name == "urgente")
        #expect(search.tags.first?.count == 2)
    }

    @Test("Mural que saiu da lista sai do índice")
    func removedBoardLeavesIndex() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let entries = try await library.listSaved()
        await search.refresh(entries: entries, tabs: tabs)
        let remaining = entries.filter { $0.manifest.name != "Vendas" }
        await search.refresh(entries: remaining, tabs: tabs)

        search.query = "acme"
        try await Task.sleep(for: .milliseconds(400))
        #expect(search.results?.groups.isEmpty == true)
    }
}
