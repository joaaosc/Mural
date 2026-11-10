import Foundation
import MuralKit
import MuralSearch
import Testing

@testable import Mural

/// ⌘F no mural: a ficha "Neste mural" restringe a busca da barra lateral ao mural da frente.
@Suite("Busca restrita a um mural")
@MainActor
struct LibrarySearchScopeTests {
    private func makeLibrary() throws -> (BoardLibrary, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SearchScope-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return (BoardLibrary(rootDirectory: directory, discardPackage: { try FileManager.default.removeItem(at: $0) }), directory)
    }

    private func makeBoard(_ name: String, items: [BoardItem], in library: BoardLibrary) async throws -> BoardID {
        let route = try await library.createNamedBoard(name)
        var snapshot = try #require(try await library.open(route))
        snapshot.board = Board(items: items)
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)
        return snapshot.manifest.id
    }

    @Test("A ficha de escopo não vira operador, guarda o mural e uma nova troca a anterior")
    func scopeTokenCarriesTheBoard() {
        let first = BoardID()
        let second = BoardID()
        let search = LibrarySearchModel(library: BoardLibrary(rootDirectory: FileManager.default.temporaryDirectory))

        search.scope(to: first)
        search.scope(to: first)
        #expect(search.tokens.count == 1)
        #expect(search.scopeBoardID == first)
        #expect(search.tokens.first?.operatorText == "")
        #expect(!search.isActive, "só o escopo não é uma busca")

        search.scope(to: second)
        #expect(search.tokens.count == 1)
        #expect(search.scopeBoardID == second)
        search.remove(search.tokens[0])
        #expect(search.scopeBoardID == nil)
    }

    @Test("Com o escopo ligado, só o mural escolhido responde, e tirar a ficha traz os outros de volta")
    func scopedSearchOnlyAnswersFromThatBoard() async throws {
        let (library, directory) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let vendas = try await makeBoard("Vendas", items: [BoardItem(kind: .text, title: "Ata", text: "gato")], in: library)
        _ = try await makeBoard("Casa", items: [BoardItem(kind: .text, title: "Lista", text: "gato")], in: library)
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        let search = LibrarySearchModel(library: library, documentCache: nil)
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)

        search.query = "gato"
        for _ in 0..<100 where search.results?.groups.count != 2 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(search.results?.groups.count == 2)

        search.scope(to: vendas)
        for _ in 0..<100 where search.results?.groups.count != 1 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(search.results?.groups.map(\.boardName) == ["Vendas"])
        #expect(search.resultBoardIDs == [vendas])

        search.remove(search.tokens[0])
        for _ in 0..<100 where search.results?.groups.count != 2 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(search.results?.groups.count == 2)
    }
}
