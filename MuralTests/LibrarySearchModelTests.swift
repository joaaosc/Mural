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

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test("A ficha vira operador, com aspas quando o valor tem espaço")
    func tokensBecomeOperators() {
        #expect(SearchToken.tag("urgente").operatorText == "tag:urgente")
        #expect(SearchToken.tag("casa nova").operatorText == "tag:\"casa nova\"")
        #expect(SearchTokenCatalog.types.first { $0.value == "foto" }?.operatorText == "tipo:foto")
        #expect(SearchTokenCatalog.colors.first { $0.value == "azul" }?.operatorText == "cor:azul")
    }

    @Test("Texto e ficha se combinam, e tirar a ficha refaz a busca")
    func textAndTokenCombine() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)

        let urgent = SearchToken.tag("urgente")
        search.toggle(urgent)
        try await waitForResults(search)
        #expect(search.composedQuery.hasPrefix("tag:urgente"))
        #expect(try #require(search.results).groups.count == 2)

        search.query = "acme"
        try await wait { search.results?.groups.count == 1 }
        #expect(search.results?.groups.first?.boardName == "Vendas")

        search.remove(urgent)
        try await wait { search.results?.groups.first?.hits.count == 1 && search.tokens.isEmpty }
        #expect(search.composedQuery == " acme" || search.composedQuery == "acme")
        #expect(search.results?.groups.count == 1)
    }

    @Test("Tipo e cor valem um por vez; etiquetas se acumulam; ligar de novo desliga")
    func tokenToggling() {
        let search = LibrarySearchModel(library: BoardLibrary(rootDirectory: FileManager.default.temporaryDirectory))
        let photo = SearchTokenCatalog.types[0]
        let note = SearchTokenCatalog.types[1]
        search.toggle(photo)
        search.toggle(note)
        #expect(search.tokens == [note])
        search.toggle(.tag("a"))
        search.toggle(.tag("b"))
        #expect(search.tokens.count == 3)
        search.toggle(.tag("a"))
        #expect(search.tokens.map(\.value) == ["nota", "b"])
    }

    @Test("O índice só nasce quando o campo ganha o foco")
    func indexStartsOnFocus() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let entries = try await library.listSaved()
        await search.refreshIfStarted(entries: entries, tabs: tabs)
        #expect(search.phase == .idle)
        #expect(!search.hasStartedIndexing)

        await search.prepareIndex(entries: entries, tabs: tabs)
        #expect(search.phase == .ready)
        #expect(search.hasStartedIndexing)
        #expect(search.tags.first?.name == "urgente")
    }

    @Test("A galeria mostra os murais com resultado; antes do índice, só pelo nome")
    func galleryBoards() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let entries = try await library.listSaved()
        let sales = try #require(entries.first { $0.manifest.name == "Vendas" }).manifest.id

        #expect(search.matchingBoardIDs(in: entries) == nil)
        search.query = "vend"
        #expect(search.matchingBoardIDs(in: entries) == [sales])
        search.query = "acme"
        #expect(search.matchingBoardIDs(in: entries) == [])

        await search.prepareIndex(entries: entries, tabs: tabs)
        try await waitForResults(search)
        #expect(search.matchingBoardIDs(in: entries) == [sales])

        search.clear()
        #expect(search.matchingBoardIDs(in: entries) == nil)
    }

    @Test("Esc limpa texto, fichas e resultados na hora")
    func clearResetsEverything() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)
        search.toggle(.tag("urgente"))
        search.query = "acme"
        try await waitForResults(search)

        search.clear()
        #expect(search.query.isEmpty)
        #expect(search.tokens.isEmpty)
        #expect(search.results == nil)
        #expect(!search.isActive)
    }

    @Test("Cada resultado diz onde achou")
    func locationDescriptions() {
        #expect(SearchField.caption.foundDescription == "na legenda")
        #expect(SearchField.tags.foundDescription == "na etiqueta")
        #expect(SearchField.embedded.foundDescription == "no cartão embutido")
    }

    @Test("Sugestões compactas escondem o que já virou ficha")
    func unselectedSuggestions() {
        let search = LibrarySearchModel(library: BoardLibrary(rootDirectory: FileManager.default.temporaryDirectory))
        let photo = SearchTokenCatalog.types[0]
        search.toggle(photo)
        search.toggle(.tag("viagem"))
        search.toggle(SearchTokenCatalog.colors[4])
        #expect(!search.unselected(SearchTokenCatalog.types).contains(photo))
        #expect(search.unselected(SearchTokenCatalog.types).count == SearchTokenCatalog.types.count - 1)
        #expect(search.tokens.count == 3)
    }

    @Test("Acerto por nome vale na hora, sem índice, e some quando há fichas")
    func nameMatchesWithoutIndex() async throws {
        let (search, _, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let entries = try await library.listSaved()
        #expect(search.phase == .idle)
        search.query = "vend"
        #expect(search.nameMatches(in: entries).map(\.manifest.name) == ["Vendas"])
        search.query = "  "
        #expect(search.nameMatches(in: entries).isEmpty)
        search.query = "vend"
        search.toggle(.tag("urgente"))
        #expect(search.nameMatches(in: entries).isEmpty)
    }

    @Test("O conjunto de murais com resultado vem do índice inteiro")
    func resultBoardIDsFromIndex() async throws {
        let (search, tabs, library, directory) = try await fixture()
        defer { try? FileManager.default.removeItem(at: directory) }
        let entries = try await library.listSaved()
        await search.refresh(entries: entries, tabs: tabs)
        search.toggle(.tag("urgente"))
        try await wait { search.resultBoardIDs?.count == 2 }
        #expect(search.resultBoardIDs == Set(entries.map(\.manifest.id)))
    }
}
