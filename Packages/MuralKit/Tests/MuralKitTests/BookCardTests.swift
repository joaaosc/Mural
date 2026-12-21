import Foundation
import MuralBook
import Testing
import UniformTypeIdentifiers

@testable import MuralKit

/// O cartão de livro (EPUB) no domínio: importação (zip e pasta do app Livros), recusas, formato 19, tamanho, posição de leitura e
/// pacote portátil. O classificador reconhece o `.epub`: arrastar ou colar um livro cria o cartão de livro.
@Suite("Cartão de livro (EPUB)")
struct BookCardTests {
    // MARK: Fixtures

    private func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralBook-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func opf(title: String?, metadata: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="uid">urn:uuid:12345</dc:identifier>
            \(title.map { "<dc:title>\($0)</dc:title>" } ?? "")
            <dc:creator>Ana Autora</dc:creator>
            <dc:language>pt-BR</dc:language>
            \(metadata)
          </metadata>
          <manifest>
            <item id="c1" href="cap1.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine><itemref idref="c1"/></spine>
        </package>
        """
    }

    /// Escreve um EPUB mínimo como PASTA (do jeito que o app Livros o guarda).
    @discardableResult
    private func writeEpubFolder(
        named name: String = "Livro.epub", in directory: URL, title: String? = "O Livro de Teste", metadata: String = "",
        extra: [String: String] = [:]
    ) throws -> URL {
        let folder = directory.appendingPathComponent(name, isDirectory: true)
        let files: [String: String] = [
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """,
            "OEBPS/content.opf": opf(title: title, metadata: metadata),
            "OEBPS/cap1.xhtml": "<html><body><p>Um</p></body></html>",
        ].merging(extra) { _, new in new }
        for (path, content) in files {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        return folder
    }

    private func makeImporter(in directory: URL) -> ItemImporter {
        ItemImporter(itemsDirectory: directory.appendingPathComponent("Items", isDirectory: true))
    }

    /// Os nomes que sobraram em `Items/`: uma importação que falha não deixa arquivo parcial.
    private func leftovers(of importer: ItemImporter) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: importer.itemsDirectory.path)) ?? []
    }

    // MARK: Importação

    @Test("A pasta .epub do app Livros vira um arquivo zip só em Items, e o cartão é de livro com o título do livro")
    func folderBecomesOneFile() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let importer = makeImporter(in: root)
        let folder = try writeEpubFolder(in: root)

        let item = try importer.importBook(at: folder)
        #expect(item.kind == .book && item.title == "O Livro de Teste")
        let name = try #require(item.fileName)
        #expect(name == "\(item.id.uuidString).epub")
        let stored = importer.itemsDirectory.appendingPathComponent(name)
        #expect(try stored.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true, "Items só aceita arquivo comum")
        #expect(try Data(contentsOf: stored).prefix(2) == Data("PK".utf8))
        #expect(try EpubPackage(archive: ZipArchive(url: stored)).title == "O Livro de Teste")
    }

    @Test("O .epub compactado é copiado como está")
    func zipIsCopied() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let importer = makeImporter(in: root)
        let zip = root.appendingPathComponent("Compactado.epub")
        try ZipArchive.writeStored(folder: try writeEpubFolder(named: "origem", in: root), to: zip)

        let item = try importer.importBook(at: zip, parentID: nil)
        #expect(item.kind == .book)
        let stored = importer.itemsDirectory.appendingPathComponent(try #require(item.fileName))
        #expect(try Data(contentsOf: stored) == Data(contentsOf: zip))
    }

    @Test("Atalho (link simbólico) para um .epub compactado guarda em Items o arquivo apontado, não o atalho")
    func symlinkToZipCopiesTarget() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let importer = makeImporter(in: root)
        let zip = root.appendingPathComponent("Compactado.epub")
        try ZipArchive.writeStored(folder: try writeEpubFolder(named: "origem", in: root), to: zip)
        let link = root.appendingPathComponent("Atalho.epub")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: zip)

        let item = try importer.importBook(at: link)
        let stored = importer.itemsDirectory.appendingPathComponent(try #require(item.fileName))
        let values = try stored.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        #expect(values.isSymbolicLink == false && values.isRegularFile == true, "Items só aceita arquivo comum")
        #expect(try Data(contentsOf: stored) == Data(contentsOf: zip))
    }

    @Test("Livro sem título nos metadados usa o nome do arquivo; o título dado vale mais que o do livro")
    func titleFallbacks() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let importer = makeImporter(in: root)
        let untitled = try writeEpubFolder(named: "Meu Arquivo.epub", in: root, title: nil)
        #expect(try importer.importBook(at: untitled).title == "Meu Arquivo")
        let titled = try writeEpubFolder(named: "Outro.epub", in: root)
        #expect(try importer.importBook(at: titled, title: "Dado por quem chamou").title == "Dado por quem chamou")
    }

    @Test("Livro protegido, de layout fixo e arquivo que não é EPUB têm erro próprio, sem deixar arquivo em Items")
    func refusals() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let importer = makeImporter(in: root)

        let protected = try writeEpubFolder(named: "Protegido.epub", in: root, extra: ["META-INF/rights.xml": "<rights/>"])
        #expect(throws: ImportError.protectedBook) { try importer.importBook(at: protected) }

        let fixed = try writeEpubFolder(
            named: "Fixo.epub", in: root, metadata: #"<meta property="rendition:layout">pre-paginated</meta>"#)
        #expect(throws: ImportError.fixedLayoutBook) { try importer.importBook(at: fixed) }

        let notAZip = root.appendingPathComponent("Texto.epub")
        try Data("isto não é um zip".utf8).write(to: notAZip)
        let noContainer = root.appendingPathComponent("Vazio.epub")
        let plain = root.appendingPathComponent("plain", isDirectory: true)
        try FileManager.default.createDirectory(at: plain, withIntermediateDirectories: true)
        try Data("só um arquivo".utf8).write(to: plain.appendingPathComponent("a.txt"))
        try ZipArchive.writeStored(folder: plain, to: noContainer)
        for source in [notAZip, noContainer] {
            do {
                _ = try importer.importBook(at: source)
                Issue.record("\(source.lastPathComponent) deveria ser recusado")
            } catch ImportError.unreadableBook {
            }
        }
        #expect(throws: ImportError.fileNotFound(root.appendingPathComponent("nada.epub"))) {
            try importer.importBook(at: root.appendingPathComponent("nada.epub"))
        }
        #expect(leftovers(of: importer).isEmpty)
    }

    @Test("Zip hostil (nome de entrada que sai da pasta) é recusado, sem arquivo em Items")
    func hostileZipIsRefused() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let importer = makeImporter(in: root)
        // O nome da entrada ganha o mesmo número de bytes ("xx/a.txt" → "../a.txt"), então o zip continua coerente.
        let folder = try writeEpubFolder(in: root, extra: ["xx/a.txt": "fora"])
        let zip = root.appendingPathComponent("Hostil.epub")
        try ZipArchive.writeStored(folder: folder, to: zip)
        var bytes = try Data(contentsOf: zip)
        let original = Data("xx/a.txt".utf8)
        let hostile = Data("../a.txt".utf8)
        var patched = 0
        var cursor = bytes.startIndex
        while let range = bytes.range(of: original, in: cursor..<bytes.endIndex) {
            bytes.replaceSubrange(range, with: hostile)
            patched += 1
            cursor = range.upperBound
        }
        #expect(patched == 2, "o nome aparece no cabeçalho local e no diretório central")
        try bytes.write(to: zip)

        do {
            _ = try importer.importBook(at: zip)
            Issue.record("o zip com nome que sai da pasta deveria ser recusado")
        } catch ImportError.unreadableBook {
        }
        #expect(leftovers(of: importer).isEmpty)
    }

    @Test("O .epub (compactado ou a pasta do Livros) que chega por arquivo vira cartão de livro, também pelo tipo uniforme")
    func classifierLinksEpubToBook() throws {
        #expect(ContentClassifier.kind(forFileAt: URL(fileURLWithPath: "/tmp/Livro.epub")) == .book)
        #expect(ContentClassifier.kind(for: .epub) == .book)
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let importer = makeImporter(in: root)
        let folder = try writeEpubFolder(in: root)
        #expect(try importer.importFile(at: folder).kind == .book, "a pasta do app Livros entra como livro, não como referência")
        let zip = root.appendingPathComponent("Compactado.epub")
        try ZipArchive.writeStored(folder: folder, to: zip)
        let fromZip = try importer.importFile(at: zip)
        #expect(fromZip.kind == .book && fromZip.fileName?.hasSuffix(".epub") == true)
        let typed = try importer.importFile(at: zip, contentTypeIdentifier: "org.idpf.epub-container")
        #expect(typed.kind == .book)
    }

    // MARK: Formato, tamanho e posição

    @Test("Cartão de livro exige a versão 19, também no iCloud; sem ele o mural volta à versão de antes")
    func bookRequiresVersion19() throws {
        #expect(Board.booksFormatVersion == 19)
        #expect(Board.currentFormatVersion >= Board.booksFormatVersion)
        #expect(ItemKind.book.storesFile)
        let note = BoardItem(kind: .text, title: "Nota")
        let book = BoardItem(kind: .book, title: "Livro", fileName: "\(UUID().uuidString).epub")
        var board = Board(items: [note])
        #expect(board.formatVersion == 1)
        board.add(book)
        #expect(board.formatVersion == Board.booksFormatVersion)
        #expect(board.syncFormatVersion == Board.booksFormatVersion)
        _ = board.remove(id: book.id)
        #expect(board.formatVersion == 1)

        let data = try JSONEncoder().encode(book)
        #expect(try JSONDecoder().decode(BoardItem.self, from: data) == book)
    }

    @Test("O cartão de livro mede 120 × 180, na proporção 2:3")
    func bookSize() {
        let size = BoardLayout.cardSize(for: .book)
        #expect(size.width == 120 && size.height == 180)
        let item = BoardItem(kind: .book, title: "Livro", fileName: "a.epub")
        #expect(abs(BoardLayout.aspectRatio(for: item) - 2.0 / 3.0) < 0.000_1)
        #expect(abs(size.width / size.height - BoardLayout.aspectRatio(for: item)) < 0.000_1)
        #expect(BoardSummary.displayOrder.contains(.book))
    }

    @Test("A posição de leitura do livro faz a ida e volta, e só vale para um cartão de livro com capítulo e fração válidos")
    func readingPositionValidation() throws {
        let book = BoardItem(kind: .book, title: "Livro", fileName: "a.epub")
        let note = BoardItem(kind: .text, title: "Nota")
        let valid = ReadingPosition.book(itemID: book.id, spineIndex: 3, fraction: 0.4)
        #expect(valid.targetItemID == book.id)
        #expect(try JSONDecoder().decode(ReadingPosition.self, from: JSONEncoder().encode(valid)) == valid)

        let positions: [UUID: ReadingPosition] = [
            book.id: valid,
            note.id: .book(itemID: note.id, spineIndex: 0, fraction: 0),
            UUID(): .book(itemID: UUID(), spineIndex: 0, fraction: 0),
        ]
        let board = Board(items: [book, note])
        #expect(BoardWorkspaceState(readingPositions: positions).canonicalized(for: board).state.readingPositions == [book.id: valid])

        for invalid in [
            ReadingPosition.book(itemID: book.id, spineIndex: -1, fraction: 0.5),
            .book(itemID: book.id, spineIndex: 0, fraction: -0.1),
            .book(itemID: book.id, spineIndex: 0, fraction: 1.1),
            .book(itemID: book.id, spineIndex: 0, fraction: .nan),
        ] {
            let result = BoardWorkspaceState(readingPositions: [book.id: invalid]).canonicalized(for: board)
            #expect(result.state.readingPositions.isEmpty, "\(invalid)")
        }
    }

    @Test("EPUB e Livros nascem em Grande, reservam a vaga real e preservam os tamanhos ao reabrir")
    @MainActor
    func newBooksUseLargeCovers() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let old = BoardItem(kind: .book, title: "Antigo", position: BoardPoint(x: 900, y: 0), fileName: "antigo.epub")
        let model = BoardModel(board: Board(items: [old]), store: BoardStore(directory: root), persistence: .deferred)
        let folder = try writeEpubFolder(in: root)
        let file = try #require(model.importFiles([folder], at: BoardPoint(x: 300, y: 300)).first)
        let draft = try #require(AppLinkClassifier.classify(URL(string: "https://books.apple.com/br/book/x/id123")!))
        let id = try #require(model.importAppLinks([draft], at: BoardPoint(x: 300, y: 300)).first)
        let store = try #require(model.item(id: id))
        #expect(file.position == BoardPoint(x: 225, y: 188))
        #expect(abs(store.position.x - file.position.x) >= 174 || abs(store.position.y - file.position.y) >= 249)
        let data = try JSONEncoder().encode(model.board)
        var reopened = try JSONDecoder().decode(Board.self, from: data)
        #expect(reopened.items.map(\.size) == [nil, BoardSize(width: 150, height: 225), BoardSize(width: 150, height: 225)])
        #expect(BoardLayout.size(of: reopened.items[0]) == (width: 120, height: 180))
        let resized = reopened.resize(id: file.id, to: BoardLayout.size(of: .normal, for: file))
        #expect(resized)
        #expect(reopened.items[1].size == nil)
    }

    // MARK: Pacote portátil

    @Test("Um pacote com cartão de livro é aceito: o arquivo .epub vale como livro")
    func packageWithABookValidates() async throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let book = BoardItem(kind: .book, title: "Livro", fileName: "\(UUID().uuidString).epub")
        let package = root.appendingPathComponent("livro.mural", isDirectory: true)
        let items = package.appendingPathComponent("Items", isDirectory: true)
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.timeIntervalSinceReferenceDate)
        }
        try encoder.encode(BoardManifest(id: BoardID(), name: "Com livro")).write(to: package.appendingPathComponent("manifest.json"))
        try encoder.encode(Board(items: [book])).write(to: package.appendingPathComponent("board.json"))
        try Data("PK".utf8).write(to: items.appendingPathComponent(try #require(book.fileName)))

        let service = BoardPortablePackageService(availableCapacity: { _ in nil })
        try await service.validate(package)

        // O mesmo arquivo com outra extensão não é um livro.
        var wrong = book
        wrong.fileName = "\(UUID().uuidString).txt"
        try encoder.encode(Board(items: [wrong])).write(to: package.appendingPathComponent("board.json"))
        try FileManager.default.removeItem(at: items.appendingPathComponent(try #require(book.fileName)))
        try Data("texto".utf8).write(to: items.appendingPathComponent(try #require(wrong.fileName)))
        await #expect(throws: BoardPortablePackageError.self) { try await service.validate(package) }
    }
}
