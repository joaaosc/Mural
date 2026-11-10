import Foundation
import MuralBook

/// Um EPUB de dois capítulos, montado numa pasta temporária e empacotado em zip, para os testes do leitor de livros.
///
/// Cada capítulo tem parágrafos suficientes para virar várias páginas numa área de 800 × 600; o primeiro tem uma frase
/// única ("lanterna verde") perto do começo e a palavra "farol" no meio e no fim, o segundo tem o título com `id` (âncora
/// do sumário) e a palavra "farol" também.
enum BookTestEpub {
    static let chapter1Path = "OEBPS/cap1.xhtml"
    static let chapter2Path = "OEBPS/cap2.xhtml"

    /// Cria `Livro.epub` dentro de `directory` e devolve o endereço do arquivo.
    static func make(in directory: URL, paragraphsPerChapter: Int = 40) throws -> URL {
        let folder = directory.appendingPathComponent("Livro", isDirectory: true)
        let files: [String: String] = [
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """,
            "OEBPS/content.opf": """
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:identifier id="uid">urn:uuid:mural-teste</dc:identifier>
                <dc:title>Livro de Teste</dc:title>
                <dc:creator>Ana Autora</dc:creator>
                <dc:language>pt-BR</dc:language>
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="c1" href="cap1.xhtml" media-type="application/xhtml+xml"/>
                <item id="c2" href="cap2.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
            </package>
            """,
            "OEBPS/nav.xhtml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
              <head><title>Sumário</title></head>
              <body>
                <nav epub:type="toc">
                  <ol>
                    <li><a href="cap1.xhtml">Primeiro capítulo</a>
                      <ol><li><a href="cap1.xhtml#meio">Meio do primeiro</a></li></ol>
                    </li>
                    <li><a href="cap2.xhtml#secao">Segundo capítulo</a></li>
                  </ol>
                </nav>
              </body>
            </html>
            """,
            chapter1Path: chapter(
                title: "Capítulo um", heading: "Primeiro capítulo", marker: "A lanterna verde acendeu na proa.",
                paragraphs: paragraphsPerChapter),
            chapter2Path: chapter(
                title: "Capítulo dois", heading: "Segundo capítulo", marker: "O barco virou ao largo da ilha.",
                paragraphs: paragraphsPerChapter, headingID: "secao"),
        ]
        for (path, content) in files {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        let epub = directory.appendingPathComponent("Livro.epub")
        try ZipArchive.writeStored(folder: folder, to: epub)
        return epub
    }

    private static func chapter(
        title: String, heading: String, marker: String, paragraphs: Int, headingID: String? = nil
    ) -> String {
        let idAttribute = headingID.map { #" id="\#($0)""# } ?? ""
        var body = "<h2\(idAttribute)>\(heading)</h2>\n<p>\(marker)</p>\n"
        for index in 1...paragraphs {
            // O farol aparece no meio (parágrafo 20) e no fim: duas ocorrências por capítulo para a busca achar.
            let extra = index == paragraphs / 2 || index == paragraphs ? " O farol piscava devagar." : ""
            let anchor = index == paragraphs / 2 && headingID == nil ? #" id="meio""# : ""
            body +=
                "<p\(anchor)>Parágrafo \(index) de \(title.lowercased()): a maré subiu devagar sobre as pedras, e o vento trouxe o cheiro de sal e de madeira molhada pelo cais inteiro.\(extra)</p>\n"
        }
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml">
              <head><title>\(title)</title></head>
              <body>
            \(body)  </body>
            </html>
            """
    }
}
