import AppIntents
import CoreGraphics
import CoreSpotlight
import CoreText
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
        #expect(SearchField.documentText.foundDescription == "no texto do documento")
        #expect(SearchLocation(kind: .pdf, index: 11, label: "12").foundDescription == "página 12")
        #expect(SearchLocation(kind: .epub, index: 2, label: "O Fim").foundDescription == "capítulo “O Fim”")
        #expect(SearchLocation(kind: .epub, index: 2, label: "").foundDescription == "capítulo 3")
    }

    /// PDF de uma linha por página, escrito na pasta `Items/` do pacote do mural antes de o mural ser gravado.
    private func writePDF(_ pages: [String], to url: URL) {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        for text in pages {
            context.beginPDFPage(nil)
            let attributed = NSAttributedString(string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
            context.textPosition = CGPoint(x: 36, y: 700)
            CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
            context.endPDFPage()
        }
        context.closePDF()
    }

    @Test("O texto de um PDF do mural entra no índice e o resultado traz a página")
    func findsTextInsideAPDF() async throws {
        let (library, directory) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let route = try await library.createNamedBoard("Manuais")
        var snapshot = try #require(try await library.open(route))
        let item = BoardItem(kind: .pdf, title: "Aspirador", fileName: "\(UUID().uuidString).pdf")
        let items = try await library.repository(for: route).packageURL(for: snapshot.manifest.id)
            .appendingPathComponent("Items", isDirectory: true)
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        writePDF(["capa do manual", "a garantia cobre defeitos"], to: items.appendingPathComponent(try #require(item.fileName)))
        snapshot.board = Board(items: [item])
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)

        let cache = DocumentTextCache(directory: directory.appendingPathComponent("cache-de-texto"))
        let search = LibrarySearchModel(library: library, documentCache: cache)
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)

        search.query = "garantia"
        try await wait { search.results?.groups.first?.hits.first?.location != nil }
        let hit = try #require(search.results?.groups.first?.hits.first)
        #expect(hit.document.title == "Aspirador")
        #expect(hit.field == .documentText)
        #expect(hit.location == SearchLocation(kind: .pdf, index: 1, label: "2"))
        #expect(hit.snippet?.text.contains("garantia cobre") == true)
    }

    @Test("Sem a pasta do mural os pedidos de documento são desconhecidos (nil), não uma lista vazia que apagaria o cache")
    func unknownPackageIsNotAnEmptyDocumentList() async throws {
        let (library, directory) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let route = try await library.createNamedBoard("Manuais")
        let boardID = try #require(try await library.open(route)).manifest.id
        let search = LibrarySearchModel(library: library, documentCache: nil)
        let pdf = BoardItem(kind: .pdf, title: "Manual", fileName: "A1.pdf")

        let found = await search.documentJobs(for: Board(items: [pdf]), boardID: boardID, route: route)
        #expect(found?.map(\.fileName) == ["A1.pdf"])
        // Rota sem mural: a pasta não existe, e isso não é "o mural não tem documentos".
        #expect(await search.documentJobs(for: Board(items: [pdf]), boardID: boardID, route: .library) == nil)
        // Mural sem PDF nem livro não precisa da pasta para saber que a lista é vazia.
        let note = BoardItem(kind: .text, title: "Nota")
        #expect(await search.documentJobs(for: Board(items: [note]), boardID: boardID, route: .library)?.isEmpty == true)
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

extension LibrarySearchModelTests {
    @Test("O OCR só começa no foco, tenta a imagem ausente de novo e não altera o pacote ou o Spotlight")
    func localImageText() async throws {
        let (library, directory) = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let route = try await library.createNamedBoard("Recibos")
        var snapshot = try #require(try await library.open(route))
        let id = snapshot.manifest.id
        let name = "\(UUID().uuidString).png"
        let item = BoardItem(kind: .image, title: "Foto", fileName: name)
        let package = try await library.repository(for: route).packageURL(for: id)
        let items = package.appendingPathComponent("Items", isDirectory: true)
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        snapshot.board = Board(items: [item])
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)
        let entries = try await library.listSaved()
        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        let cacheURL = directory.appendingPathComponent("ImageText")
        let marker = "privadoexclusivoocr"
        let extractor = ImageTextExtractor(supportedLanguages: ["pt-BR"]) { _ in [marker] }
        let cache = ImageTextCache(directory: cacheURL)
        let search = LibrarySearchModel(library: library, documentCache: nil, imageCache: cache, imageExtractor: extractor)
        search.query = marker
        await search.refreshIfStarted(entries: entries, tabs: tabs)
        #expect(!search.hasStartedIndexing)
        await search.prepareIndex(entries: entries, tabs: tabs)
        #expect(search.results?.groups.isEmpty == true)

        let context = try #require(
            CGContext(
                data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let pixels = try #require(context.makeImage())
        let data = try #require(await PasteboardImporter.pngData(from: pixels))
        try data.write(to: items.appendingPathComponent(name))
        func packageBytes() throws -> [String: Data] {
            var bytes: [String: Data] = [:]
            for path in try FileManager.default.subpathsOfDirectory(atPath: package.path) {
                let url = package.appendingPathComponent(path)
                if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                    bytes[path] = try Data(contentsOf: url)
                }
            }
            return bytes
        }
        let original = try packageBytes()
        #expect(original["board.json"] != nil && original["manifest.json"] != nil)
        await search.refreshIfStarted(entries: entries, tabs: tabs)
        try await wait { search.resultBoardIDs == [id] }
        let hit = try #require(search.results?.groups.first?.hits.first)
        #expect(hit.document.id == .item(id, item.id) && hit.field == .imageText && hit.location == nil)
        #expect(search.matchingBoardIDs(in: entries) == [id])
        let entity = try #require(try await BoardEntityQuery(library: library).entities(for: [id.rawValue]).first)
        let attributes = await CSSearchableItem(appEntity: entity).attributeSet
        #expect(attributes.title == "Recibos" && attributes.textContent == nil && attributes.contentDescription == nil)
        #expect(attributes.keywords == nil && attributes.thumbnailData == nil)
        let sidebar = tabs.sidebarLibrary
        let manifest = package.appendingPathComponent("manifest.json")
        let saved = try Data(contentsOf: manifest)
        try Data("invalid".utf8).write(to: manifest)
        await sidebar.refresh(revision: 1, tabs: tabs)
        #expect(sidebar.unreadable.contains { $0.packageName == package.lastPathComponent })
        let v1 = cacheURL.appendingPathComponent("v1")
        let files = try FileManager.default.contentsOfDirectory(atPath: v1.path)
        #expect(!files.isEmpty)
        await search.refreshIfStarted(entries: sidebar.entries, tabs: tabs)
        await search.documentIndexer.waitUntilIdle()
        #expect(try Set(files).isSubset(of: FileManager.default.contentsOfDirectory(atPath: v1.path)))

        try saved.write(to: manifest)
        await sidebar.refresh(revision: 2, tabs: tabs)
        #expect(sidebar.unreadable.isEmpty)
        await search.refreshIfStarted(entries: [], tabs: tabs)
        #expect(search.results?.groups.isEmpty == true)
        try await wait { (try? FileManager.default.contentsOfDirectory(atPath: v1.path)) == [] }
        #expect(try FileManager.default.contentsOfDirectory(atPath: v1.path).isEmpty)
        await search.refreshIfStarted(entries: entries, tabs: tabs)
        try await wait { search.resultBoardIDs == [id] }
        #expect(search.resultBoardIDs == [id])
        #expect(try packageBytes() == original)
    }

    @Test("Pressão de memória coalescida com normal ainda pausa o OCR de imagens")
    func memoryPressureTreatsCoalescedWarningOrCriticalAsLowMemory() {
        #expect(!LibrarySearchModel.isLowMemory([]))
        #expect(!LibrarySearchModel.isLowMemory(.normal))
        #expect(LibrarySearchModel.isLowMemory(.warning))
        #expect(LibrarySearchModel.isLowMemory(.critical))
        #expect(LibrarySearchModel.isLowMemory([.normal, .warning]))
        #expect(LibrarySearchModel.isLowMemory([.normal, .critical]))
    }
}
