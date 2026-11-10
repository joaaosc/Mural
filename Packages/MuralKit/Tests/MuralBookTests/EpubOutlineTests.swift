import Foundation
import Testing

@testable import MuralBook

struct EpubOutlineTests {
    private typealias Entry = EpubOutline.Entry

    private func outline(_ files: [(String, String)]) throws -> EpubOutline {
        let archive = try EpubFixture.archive(files)
        return EpubOutline(package: try EpubPackage(archive: archive), archive: archive)
    }

    private func tuples(_ outline: EpubOutline) -> [String] {
        outline.entries.map { "\($0.level)|\($0.title)|\($0.path)|\($0.fragment ?? "-")" }
    }

    @Test func navDoEpub3TemTresNiveis() throws {
        let result = try outline(EpubFixture.epub3Files())
        // O `nav` de marcos (`landmarks`) é ignorado; o link remoto e o que sai da raiz não viram entrada; o `span` sem
        // link não vira entrada, mas as filhas dele seguem no nível seguinte.
        #expect(
            tuples(result) == [
                "0|Parte Um|OEBPS/Text/cap 1.xhtml|-",
                "1|Capítulo 2|OEBPS/Text/cap2.xhtml|sec1",
                "2|Seção|OEBPS/Text/cap3.xhtml|fim",
                "1|Âncora local|OEBPS/nav.xhtml|topo",
            ])
    }

    @Test func ncxDoEpub2ComNiveis() throws {
        let result = try outline(EpubFixture.epub2Files())
        #expect(
            tuples(result) == [
                "0|Capítulo Um|OEBPS/Text/cap1.xhtml|-",
                "1|Seção 1.1|OEBPS/Text/cap1.xhtml|s11",
                "0|Capítulo Dois|OEBPS/Text/cap2.xhtml|-",
            ])
    }

    @Test func ncxEhOReservaQuandoONavNaoDaEntradas() throws {
        // EPUB 3 de transição: `nav` sem a lista de sumário e `toc.ncx` ao lado.
        let opf = EpubFixture.opf3(manifest: #"<item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>"#)
        let emptyNav = #"<html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"/></body></html>"#
        var files = EpubFixture.epub3Files(opf: opf, extra: [("OEBPS/toc.ncx", EpubFixture.ncx2)])
        files[3] = ("OEBPS/nav.xhtml", emptyNav)
        let result = try outline(files)
        #expect(result.entries.map(\.title) == ["Capítulo Um", "Seção 1.1", "Capítulo Dois"])
    }

    @Test func sumarioDefeituosoEsvaziaAListaSemImpedirAAbertura() throws {
        var files = EpubFixture.epub3Files()
        files[3] = ("OEBPS/nav.xhtml", "<html><body><nav>não fecha")
        #expect(try outline(files).entries.isEmpty)
        // Sem `nav` nem NCX.
        #expect(try outline(EpubFixture.epub3Files(opf: EpubFixture.opf3()).filter { $0.0 != "OEBPS/nav.xhtml" }).entries.isEmpty)
    }

    @Test func maisDeDoisMilEntradasSaoCortadas() throws {
        let items = (0..<2_500).map { #"<li><a href="Text/c\#($0).xhtml">Capítulo \#($0)</a></li>"# }.joined()
        let nav = """
            <html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol>\(items)</ol></nav></body></html>
            """
        var files = EpubFixture.epub3Files()
        files[3] = ("OEBPS/nav.xhtml", nav)
        let result = try outline(files)
        #expect(result.entries.count == EpubOutline.maxEntries)
        #expect(result.entries.count == 2_000)
        #expect(result.entries.last?.title == "Capítulo 1999")
    }

    @Test func maisDeOitoNiveisSaoCortados() throws {
        let depth = 12
        var nav = ""
        for level in 0..<depth { nav += #"<ol><li><a href="c\#(level).xhtml">N\#(level)</a>"# }
        nav += String(repeating: "</li></ol>", count: depth)
        let html = #"<html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc">\#(nav)</nav></body></html>"#
        var files = EpubFixture.epub3Files()
        files[3] = ("OEBPS/nav.xhtml", html)
        let result = try outline(files)
        #expect(result.entries.map(\.level) == Array(0..<EpubOutline.maxLevels))
        #expect(EpubOutline.maxLevels == 8)
    }

    @Test func ncxComMaisDeOitoNiveisTambemEhCortado() throws {
        let depth = 12
        var points = ""
        for level in 0..<depth {
            points += #"<navPoint id="p\#(level)"><navLabel><text>N\#(level)</text></navLabel><content src="c\#(level).xhtml"/>"#
        }
        points += String(repeating: "</navPoint>", count: depth)
        let ncx = #"<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap>\#(points)</navMap></ncx>"#
        var files = EpubFixture.epub2Files()
        files[3] = ("OEBPS/toc.ncx", ncx)
        #expect(try outline(files).entries.map(\.level) == Array(0..<8))
    }
}
