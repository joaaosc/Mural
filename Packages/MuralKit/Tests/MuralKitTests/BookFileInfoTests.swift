import Foundation
import Testing

@testable import MuralKit

/// O autor e a capa de um livro EPUB para o cartão: lidos do arquivo guardado em `Items/`, sem derrubar nada quando faltam.
@Suite("Autor e capa de um EPUB")
struct BookFileInfoTests {
    private func scratch() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralBookInfo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Um EPUB como pasta (o jeito do app Livros), importado para `Items/`; devolve o arquivo guardado.
    private func importedBook(in root: URL, creators: String, cover: Data?, coverDeclared: Bool = true) throws -> URL {
        let folder = root.appendingPathComponent("Livro.epub", isDirectory: true)
        let coverItem = coverDeclared ? #"<item id="capa" href="capa.png" media-type="image/png" properties="cover-image"/>"# : ""
        let files: [String: Data] = [
            "mimetype": Data("application/epub+zip".utf8),
            "META-INF/container.xml": Data(
                """
                <?xml version="1.0"?>
                <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
                  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
                </container>
                """.utf8),
            "OEBPS/content.opf": Data(
                """
                <?xml version="1.0"?>
                <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
                  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                    <dc:identifier id="uid">urn:uuid:1</dc:identifier>
                    <dc:title>Dom Casmurro</dc:title>
                    \(creators)
                    <dc:language>pt-BR</dc:language>
                  </metadata>
                  <manifest>
                    <item id="c1" href="cap1.xhtml" media-type="application/xhtml+xml"/>
                    \(coverItem)
                  </manifest>
                  <spine><itemref idref="c1"/></spine>
                </package>
                """.utf8),
            "OEBPS/cap1.xhtml": Data("<html><body><p>Um</p></body></html>".utf8),
        ].merging(cover.map { ["OEBPS/capa.png": $0] } ?? [:]) { _, new in new }
        for (path, data) in files {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let importer = ItemImporter(itemsDirectory: root.appendingPathComponent("Items", isDirectory: true))
        let item = try importer.importBook(at: folder)
        return importer.itemsDirectory.appendingPathComponent(try #require(item.fileName))
    }

    @Test("Devolve o primeiro autor e os bytes da capa declarada")
    func authorAndCover() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let cover = Data("capa-de-mentira".utf8)
        let file = try importedBook(
            in: root, creators: "<dc:creator>  Machado de Assis </dc:creator><dc:creator>Outro</dc:creator>", cover: cover)
        let info = try #require(BookFileInfo.read(at: file))
        #expect(info.author == "Machado de Assis")
        #expect(info.coverData == cover)
    }

    @Test("Sem autor nem capa, os dois voltam nulos mas o livro continua legível")
    func nothingDeclared() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = try importedBook(in: root, creators: "", cover: nil, coverDeclared: false)
        let info = try #require(BookFileInfo.read(at: file))
        #expect(info.author == nil && info.coverData == nil)
    }

    @Test("Capa declarada mas ausente do zip, ou acima do teto, vira nula")
    func missingOrOversizedCover() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let missing = try importedBook(in: root, creators: "<dc:creator>Ana</dc:creator>", cover: nil)
        #expect(BookFileInfo.read(at: missing)?.coverData == nil)
        let rootBig = try scratch()
        defer { try? FileManager.default.removeItem(at: rootBig) }
        let big = Data(count: BookFileInfo.maximumCoverBytes + 1)
        let oversized = try importedBook(in: rootBig, creators: "<dc:creator>Ana</dc:creator>", cover: big)
        let info = try #require(BookFileInfo.read(at: oversized))
        #expect(info.author == "Ana" && info.coverData == nil)
    }

    @Test("Um arquivo que não é EPUB não vira informação")
    func notAnEpub() throws {
        let root = try scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("x.epub")
        try Data("texto".utf8).write(to: file)
        #expect(BookFileInfo.read(at: file) == nil)
    }
}
