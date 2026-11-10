import Foundation
import Testing

@testable import MuralBook

/// O XML de um EPUB vem de fora: entidades, profundidade, quantidade de elementos e tamanho têm teto.
struct EpubXMLSafetyTests {
    private func package(opf: String) throws -> EpubPackage {
        try EpubPackage(archive: EpubFixture.archive(EpubFixture.epub3Files(opf: opf)))
    }

    private func opf(prolog: String = "", title: String = "Título", inside: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        \(prolog)
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>\(title)</dc:title></metadata>
          <manifest/><spine/>\(inside)
        </package>
        """
    }

    @Test func entidadeExternaNaoEhResolvida() {
        let hostile = opf(prolog: #"<!DOCTYPE package [<!ENTITY xxe SYSTEM "file:///etc/passwd">]>"#, title: "&xxe;")
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) { try self.package(opf: hostile) }
    }

    @Test func entidadesQueSeMultiplicamSaoRecusadas() {
        let laughs = """
            <!DOCTYPE package [
              <!ENTITY a "aaaaaaaaaa">
              <!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">
              <!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;">
            ]>
            """
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) { try self.package(opf: opf(prolog: laughs, title: "&c;")) }
    }

    @Test func dtdExternaSemEntidadeNaoEhBuscada() throws {
        // Sem `<!ENTITY>` o documento passa, mas o `XMLParser` não pode abrir o arquivo que o DOCTYPE cita.
        let epub = try package(opf: opf(prolog: #"<!DOCTYPE package SYSTEM "file:///etc/passwd">"#, title: "Sem busca"))
        #expect(epub.title == "Sem busca")
    }

    @Test func profundidadeAcimaDoTetoEhRecusada() throws {
        func nested(_ depth: Int) -> String {
            String(repeating: "<a>", count: depth) + String(repeating: "</a>", count: depth)
        }
        // `package` e `metadata` ocupam dois níveis: 200 aninhados cabem, 300 não.
        #expect(try package(opf: opf(inside: nested(200))).title == "Título")
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) { try self.package(opf: opf(inside: nested(300))) }
    }

    @Test func elementosDemaisSaoRecusados() {
        let flat = String(repeating: "<a/>", count: XMLParsing.maxNodes + 1)
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) { try self.package(opf: opf(inside: flat)) }
    }

    @Test func xmlMaiorQueQuatroMebibytesEhRecusadoAntesDeLer() throws {
        // Guardado e preenchido por um comentário: o zip aceita (sem razão de compressão) e o teto do XML recusa.
        let padding = String(repeating: "x", count: XMLParsing.maxBytes)
        let big = opf(inside: "<!-- \(padding) -->")
        let zip = ZipBuilder([
            ZipBuilder.deflated("META-INF/container.xml", EpubFixture.container()),
            ZipBuilder.stored("OEBPS/content.opf", big),
        ]).build()
        #expect(throws: EpubError.xmlTooLarge("OEBPS/content.opf")) { try EpubPackage(archive: ZipArchive(data: zip)) }
    }

    @Test func xmlMalFormadoEhRecusado() {
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) { try self.package(opf: "<package><metadata></package>") }
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) { try self.package(opf: "") }
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) { try self.package(opf: "isto não é xml") }
    }

    // MARK: Entidades em outras codificações

    /// Duas variantes de DTD interno: a cadeia que se multiplica (o `libxml2` desta versão já a recusa por conta própria)
    /// e uma entidade simples, que ele aceita; só a recusa do nosso lado barra a segunda.
    private let entityVariants: [(declarations: String, reference: String)] = [
        (
            """
            <!ENTITY a "aaaaaaaaaa">
            <!ENTITY b "&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;">
            <!ENTITY c "&b;&b;&b;&b;&b;&b;&b;&b;&b;&b;">
            """, "&c;"
        ),
        (#"<!ENTITY a "aaaaaaaaaa">"#, "&a;"),
    ]

    private func document(encoding: String, declarations: String, _ body: String) -> String {
        """
        <?xml version="1.0" encoding="\(encoding)"?>
        <!DOCTYPE package [\(declarations)]>
        \(body)
        """
    }

    @Test(.timeLimit(.minutes(1))) func entidadesSaoRecusadasEmQualquerCodificacao() throws {
        // Em UTF-16 as letras de `<!ENTITY` têm um zero entre elas e a busca nos bytes crus não as vê.
        for (label, encoding) in [("UTF-8", String.Encoding.utf8), ("UTF-16", .utf16)] {
            for variant in entityVariants {
                let opf = document(
                    encoding: label, declarations: variant.declarations,
                    """
                    <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
                      <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>\(variant.reference)</dc:title></metadata>
                      <manifest/><spine/>
                    </package>
                    """)
                let zip = ZipBuilder([
                    ZipBuilder.deflated("META-INF/container.xml", EpubFixture.container()),
                    ZipBuilder.deflated("OEBPS/content.opf", try #require(opf.data(using: encoding))),
                ]).build()
                #expect(throws: EpubError.invalidXML("OEBPS/content.opf"), "\(label), \(variant.reference)") {
                    try EpubPackage(archive: ZipArchive(data: zip))
                }
            }
        }
    }

    @Test func capituloQueDeclaraEntidadesNaoPassaPeloLeitorEstrito() throws {
        for variant in entityVariants {
            let xhtml = document(
                encoding: "UTF-16", declarations: variant.declarations, "<html><body><p>\(variant.reference)</p></body></html>")
            #expect(EpubText.strictText(try #require(xhtml.data(using: .utf16))) == nil, "\(variant.reference)")
        }
        // Controle: o mesmo capítulo em UTF-16, sem declarações, é lido normalmente.
        let plain = document(encoding: "UTF-16", declarations: "", "<html><body><p>texto</p></body></html>")
        #expect(EpubText.strictText(try #require(plain.data(using: .utf16)))?.text == "texto")
    }
}
