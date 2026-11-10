import Foundation

@testable import MuralBook

/// EPUBs mínimos montados em memória. Tudo vai com deflate, menos o `mimetype`, como num EPUB de verdade.
enum EpubFixture {
    static func container(opf: String = "OEBPS/content.opf") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="\(opf)" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>
        """
    }

    static func zipData(_ files: [(String, String)]) -> Data {
        ZipBuilder(
            files.map { path, content in
                path == "mimetype" ? ZipBuilder.stored(path, content) : ZipBuilder.deflated(path, content)
            }
        ).build()
    }

    static func archive(_ files: [(String, String)]) throws -> ZipArchive {
        try ZipArchive(data: zipData(files))
    }

    // MARK: EPUB 3

    static func opf3(metadata: String = "", manifest: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="uid">urn:uuid:12345</dc:identifier>
            <dc:title>O Livro de Teste</dc:title>
            <dc:creator id="a1">Ana Autora</dc:creator>
            <dc:creator id="a2">Beto Autor</dc:creator>
            <dc:language>pt-BR</dc:language>
            \(metadata)
          </metadata>
          <manifest>
            <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="c1" href="Text/cap%201.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="Text/cap2.xhtml" media-type="application/xhtml+xml"/>
            <item id="c3" href="Text/cap3.xhtml" media-type="application/xhtml+xml"/>
            <item id="notas" href="Text/notas.xhtml" media-type="application/xhtml+xml"/>
            <item id="capa" href="Images/capa.jpg" media-type="image/jpeg" properties="cover-image"/>
            <item id="externo" href="https://exemplo.com/fonte.css" media-type="text/css"/>
            \(manifest)
          </manifest>
          <spine>
            <itemref idref="c1"/>
            <itemref idref="c2"/>
            <itemref idref="notas" linear="no"/>
            <itemref idref="c3"/>
            <itemref idref="nao-existe"/>
          </spine>
        </package>
        """
    }

    static let nav3 = """
        <?xml version="1.0" encoding="UTF-8"?>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
          <head><title>Sumário</title></head>
          <body>
            <nav epub:type="landmarks"><ol><li><a href="Text/notas.xhtml">Marco</a></li></ol></nav>
            <nav epub:type="toc">
              <ol>
                <li><a href="Text/cap%201.xhtml">Parte Um</a>
                  <ol>
                    <li><a href="Text/cap2.xhtml#sec1">Capítulo 2</a>
                      <ol><li><a href="Text/cap3.xhtml#fim">Seção</a></li></ol>
                    </li>
                  </ol>
                </li>
                <li><span>Rótulo sem link</span>
                  <ol><li><a href="#topo">Âncora local</a></li></ol>
                </li>
                <li><a href="https://exemplo.com/">Fora do livro</a></li>
                <li><a href="../../fora.xhtml">Sai da raiz</a></li>
              </ol>
            </nav>
          </body>
        </html>
        """

    /// EPUB 3 completo: título, dois autores, três capítulos lineares, uma nota não linear, capa e `nav`.
    static func epub3Files(opf: String = opf3(), extra: [(String, String)] = []) -> [(String, String)] {
        [
            ("mimetype", "application/epub+zip"),
            ("META-INF/container.xml", container()),
            ("OEBPS/content.opf", opf),
            ("OEBPS/nav.xhtml", nav3),
            ("OEBPS/Text/cap 1.xhtml", "<html><body><p>Um</p></body></html>"),
            ("OEBPS/Text/cap2.xhtml", "<html><body><p>Dois</p></body></html>"),
            ("OEBPS/Text/cap3.xhtml", "<html><body><p>Três</p></body></html>"),
            ("OEBPS/Text/notas.xhtml", "<html><body><p>Notas</p></body></html>"),
            ("OEBPS/Images/capa.jpg", "jpeg falso"),
        ] + extra
    }

    // MARK: EPUB 2

    static let opf2 = """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="uid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
            <dc:identifier id="uid">isbn:123</dc:identifier>
            <dc:title>Livro Antigo</dc:title>
            <dc:creator opf:role="aut">Carlos Clássico</dc:creator>
            <dc:language>en</dc:language>
            <meta name="cover" content="capa-img"/>
          </metadata>
          <manifest>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="c1" href="Text/cap1.xhtml" media-type="application/xhtml+xml"/>
            <item id="c2" href="Text/cap2.xhtml" media-type="application/xhtml+xml"/>
            <item id="capa-img" href="Images/capa.png" media-type="image/png"/>
          </manifest>
          <spine toc="ncx">
            <itemref idref="c1"/>
            <itemref idref="c2"/>
          </spine>
        </package>
        """

    static let ncx2 = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
          <head><meta name="dtb:uid" content="isbn:123"/></head>
          <docTitle><text>Livro Antigo</text></docTitle>
          <navMap>
            <navPoint id="n1" playOrder="1">
              <navLabel><text>Capítulo Um</text></navLabel>
              <content src="Text/cap1.xhtml"/>
              <navPoint id="n2" playOrder="2">
                <navLabel><text>Seção 1.1</text></navLabel>
                <content src="Text/cap1.xhtml#s11"/>
              </navPoint>
            </navPoint>
            <navPoint id="n3" playOrder="3">
              <navLabel><text>Capítulo   Dois</text></navLabel>
              <content src="Text/cap2.xhtml"/>
            </navPoint>
          </navMap>
        </ncx>
        """

    static func epub2Files() -> [(String, String)] {
        [
            ("mimetype", "application/epub+zip"),
            ("META-INF/container.xml", container()),
            ("OEBPS/content.opf", opf2),
            ("OEBPS/toc.ncx", ncx2),
            ("OEBPS/Text/cap1.xhtml", "<html><body><p>Um</p></body></html>"),
            ("OEBPS/Text/cap2.xhtml", "<html><body><p>Dois</p></body></html>"),
            ("OEBPS/Images/capa.png", "png falso"),
        ]
    }
}
