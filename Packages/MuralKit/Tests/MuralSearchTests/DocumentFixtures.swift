import CoreGraphics
import CoreText
import Foundation
import MuralBook

/// PDFs e EPUBs mínimos montados no disco temporário, para os testes de extração, cache e indexação.
enum DocumentFixtures {
    /// Uma pasta nova e vazia; quem a pede a apaga no fim com `defer`.
    static func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("mural-doc-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// PDF com uma linha de texto por página. `userPassword` pede senha para abrir; `allowsCopying: false` proíbe copiar o texto.
    static func writePDF(
        _ pages: [String], to url: URL, userPassword: String? = nil, allowsCopying: Bool = true
    ) {
        var info: [CFString: Any] = [:]
        if let userPassword {
            info[kCGPDFContextUserPassword] = userPassword
            info[kCGPDFContextOwnerPassword] = userPassword + "-dono"
        }
        if !allowsCopying {
            info[kCGPDFContextAllowsCopying] = false
            info[kCGPDFContextOwnerPassword] = "dono"
        }
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, info as CFDictionary) else { return }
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

    /// EPUB 3 com um capítulo por item de `chapters` (o título vai para o sumário). `extra` acrescenta arquivos ao zip.
    static func writeEPUB(chapters: [(title: String, body: String)], extra: [String: String] = [:], to url: URL) throws {
        let folder = url.deletingLastPathComponent().appendingPathComponent("src-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var files: [String: String] = [
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """,
        ]
        let manifest = chapters.indices.map {
            #"<item id="c\#($0)" href="cap\#($0).xhtml" media-type="application/xhtml+xml"/>"#
        }.joined(separator: "\n")
        let spine = chapters.indices.map { #"<itemref idref="c\#($0)"/>"# }.joined(separator: "\n")
        files["OEBPS/content.opf"] = """
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:identifier id="uid">urn:uuid:teste</dc:identifier><dc:title>Livro de Teste</dc:title><dc:language>pt-BR</dc:language>
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                \(manifest)
              </manifest>
              <spine>\(spine)</spine>
            </package>
            """
        let links = chapters.enumerated().map { #"<li><a href="cap\#($0.offset).xhtml">\#($0.element.title)</a></li>"# }
            .joined(separator: "\n")
        files["OEBPS/nav.xhtml"] = """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
            <nav epub:type="toc"><ol>\(links)</ol></nav></body></html>
            """
        for (position, chapter) in chapters.enumerated() {
            files["OEBPS/cap\(position).xhtml"] = """
                <html xmlns="http://www.w3.org/1999/xhtml"><head><title>x</title></head>
                <body><h1>\(chapter.title)</h1><p>\(chapter.body)</p></body></html>
                """
        }
        for (path, content) in extra { files[path] = content }
        for (path, content) in files {
            let destination = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: destination)
        }
        try ZipArchive.writeStored(folder: folder, to: url)
    }
}
