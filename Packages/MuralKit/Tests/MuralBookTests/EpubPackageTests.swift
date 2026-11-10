import Foundation
import Testing

@testable import MuralBook

struct EpubPackageTests {
    private func package(_ files: [(String, String)]) throws -> EpubPackage {
        try EpubPackage(archive: EpubFixture.archive(files))
    }

    // MARK: EPUB 3 e EPUB 2

    @Test func epub3LeTodosOsCampos() throws {
        let epub = try package(EpubFixture.epub3Files())

        #expect(epub.packagePath == "OEBPS/content.opf")
        #expect(epub.title == "O Livro de Teste")
        #expect(epub.authors == ["Ana Autora", "Beto Autor"])
        #expect(epub.language == "pt-BR")
        #expect(!epub.isFixedLayout)
        #expect(!epub.isProtected)

        // Manifesto: caminhos já resolvidos contra a pasta do OPF e sem `%20`; item remoto (https) fica de fora.
        #expect(epub.manifest.map(\.id) == ["nav", "c1", "c2", "c3", "notas", "capa"])
        #expect(epub.item(id: "c1")?.path == "OEBPS/Text/cap 1.xhtml")
        #expect(epub.item(id: "c1")?.mediaType == "application/xhtml+xml")
        #expect(epub.item(id: "externo") == nil)
        #expect(epub.item(id: "nav")?.properties == ["nav"])

        // Espinha: a nota não linear só entra quando pedida; a referência a id inexistente some.
        #expect(epub.spine().map(\.id) == ["c1", "c2", "c3"])
        #expect(epub.spine(includingNonLinear: true).map(\.id) == ["c1", "c2", "notas", "c3"])
        #expect(epub.spineEntries.map(\.isLinear) == [true, true, false, true])

        #expect(epub.coverImage?.id == "capa")
        #expect(epub.coverImage?.path == "OEBPS/Images/capa.jpg")
        #expect(epub.navigationItem?.path == "OEBPS/nav.xhtml")
        #expect(epub.ncxItem == nil)
    }

    @Test func caminhoComPorcentagemViraArquivoDoZip() throws {
        let archive = try EpubFixture.archive(EpubFixture.epub3Files())
        let epub = try EpubPackage(archive: archive)
        let chapter = try #require(epub.item(id: "c1"))
        #expect(try archive.data(named: chapter.path) == Data("<html><body><p>Um</p></body></html>".utf8))
    }

    @Test func epub2LeTodosOsCampos() throws {
        let epub = try package(EpubFixture.epub2Files())

        #expect(epub.title == "Livro Antigo")
        #expect(epub.authors == ["Carlos Clássico"])
        #expect(epub.language == "en")
        #expect(!epub.isFixedLayout)
        #expect(!epub.isProtected)
        #expect(epub.spine().map(\.path) == ["OEBPS/Text/cap1.xhtml", "OEBPS/Text/cap2.xhtml"])
        // Capa do EPUB 2: `<meta name="cover" content="id">`.
        #expect(epub.coverImage?.path == "OEBPS/Images/capa.png")
        #expect(epub.navigationItem == nil)
        #expect(epub.ncxItem?.path == "OEBPS/toc.ncx")
    }

    @Test func capaPelaPropriedadeVenceOMetaDoEpub2() throws {
        let opf = EpubFixture.opf3(
            metadata: #"<meta name="cover" content="c2"/>"#)
        #expect(try package(EpubFixture.epub3Files(opf: opf)).coverImage?.id == "capa")
    }

    @Test func livroSemMetadadosAbreComCamposVazios() throws {
        let opf = """
            <?xml version="1.0"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0"><manifest/><spine/></package>
            """
        let epub = try package([
            ("META-INF/container.xml", EpubFixture.container(opf: "livro.opf")), ("livro.opf", opf),
        ])
        #expect(epub.title == nil)
        #expect(epub.authors.isEmpty)
        #expect(epub.language == nil)
        #expect(epub.manifest.isEmpty)
        #expect(epub.spine().isEmpty)
        #expect(epub.coverImage == nil)
        #expect(epub.packagePath == "livro.opf")
    }

    @Test func opfNaRaizResolveCaminhosSemPasta() throws {
        let opf = """
            <?xml version="1.0"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
              <manifest><item id="a" href="./sub/../a.xhtml" media-type="application/xhtml+xml"/></manifest>
              <spine><itemref idref="a"/></spine>
            </package>
            """
        let epub = try package([
            ("META-INF/container.xml", EpubFixture.container(opf: "livro.opf")), ("livro.opf", opf),
        ])
        #expect(epub.item(id: "a")?.path == "a.xhtml")
    }

    // MARK: Caminhos que saem da raiz

    @Test(arguments: [
        "../../fora.xhtml", "../../../x", "%2e%2e/%2e%2e/fora.xhtml", "%2E%2E%2F%2E%2E%2Ffora.xhtml", "/absoluto.xhtml",
        "Text\\..\\..\\x.xhtml", "Text/a%00b.xhtml", "%5c..%5cfora.xhtml", "",
    ])
    func manifestoQueSaiDaRaizEhRecusado(_ href: String) {
        let opf = EpubFixture.opf3(manifest: #"<item id="x" href="\#(href)" media-type="application/xhtml+xml"/>"#)
        #expect(throws: EpubError.unsafePath(href)) { try self.package(EpubFixture.epub3Files(opf: opf)) }
    }

    @Test func subirUmNivelDentroDaRaizEhAceito() throws {
        // O OPF está em OEBPS/: `../x.xhtml` cai na raiz do zip, que ainda é dentro do arquivo.
        let opf = EpubFixture.opf3(manifest: #"<item id="x" href="../x.xhtml" media-type="application/xhtml+xml"/>"#)
        #expect(try package(EpubFixture.epub3Files(opf: opf)).item(id: "x")?.path == "x.xhtml")
    }

    @Test func opfNaRaizNaoPodeSubirNemUmNivel() {
        let opf = """
            <?xml version="1.0"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
              <manifest><item id="a" href="../fora.xhtml" media-type="application/xhtml+xml"/></manifest><spine/>
            </package>
            """
        #expect(throws: EpubError.unsafePath("../fora.xhtml")) {
            try self.package([("META-INF/container.xml", EpubFixture.container(opf: "livro.opf")), ("livro.opf", opf)])
        }
    }

    @Test(arguments: ["../livro.opf", "/livro.opf", "%2e%2e/livro.opf"])
    func containerQueApontaParaForaDaRaizEhRecusado(_ path: String) {
        #expect(throws: EpubError.unsafePath(path)) {
            try self.package([("META-INF/container.xml", EpubFixture.container(opf: path))])
        }
    }

    // MARK: Container e OPF ausentes ou ruins

    @Test func semContainerNaoEhEpub() {
        #expect(throws: EpubError.missingContainer) { try self.package([("OEBPS/content.opf", EpubFixture.opf3())]) }
    }

    @Test func containerSemRootfileEhRecusado() {
        let container = #"<container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles/></container>"#
        #expect(throws: EpubError.missingRootfile) { try self.package([("META-INF/container.xml", container)]) }
    }

    @Test func opfIndicadoMasAusenteEhRecusado() {
        #expect(throws: EpubError.missingPackageDocument("OEBPS/content.opf")) {
            try self.package([("META-INF/container.xml", EpubFixture.container())])
        }
    }

    @Test func opfQueNaoEhXMLEhRecusado() {
        #expect(throws: EpubError.invalidXML("OEBPS/content.opf")) {
            try self.package(EpubFixture.epub3Files(opf: "<package><manifest></package>"))
        }
    }

    @Test func containerDoEpub2PodeTerOutrosRootfiles() throws {
        let container = """
            <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>
              <rootfile full-path="alt/outro.pdf" media-type="application/pdf"/>
              <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
            </rootfiles></container>
            """
        var files = EpubFixture.epub2Files()
        files[1] = ("META-INF/container.xml", container)
        #expect(try package(files).packagePath == "OEBPS/content.opf")
    }

    // MARK: Proteção

    private let embedding = "http://www.idpf.org/2008/embedding"
    private let adobeFonts = "http://ns.adobe.com/pdf/enc#RC"

    private func encryption(_ algorithms: [String]) -> String {
        let blocks = algorithms.enumerated().map { index, algorithm in
            """
            <enc:EncryptedData><enc:EncryptionMethod Algorithm="\(algorithm)"/>
              <enc:CipherData><enc:CipherReference URI="OEBPS/Fonts/f\(index).otf"/></enc:CipherData></enc:EncryptedData>
            """
        }
        return """
            <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
            \(blocks.joined(separator: "\n"))
            </encryption>
            """
    }

    @Test func ofuscacaoDeFonteNaoEhProtecao() throws {
        let files = EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", encryption([embedding, adobeFonts]))])
        #expect(try package(files).isProtected == false)
    }

    @Test func outroAlgoritmoEhProtecao() throws {
        let aes = "http://www.w3.org/2001/04/xmlenc#aes128-cbc"
        // Mesmo misturado com ofuscação de fonte, um único algoritmo de cifragem de verdade protege o livro.
        let files = EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", encryption([embedding, aes]))])
        #expect(try package(files).isProtected)
    }

    @Test func rightsXMLEhProtecao() throws {
        let files = EpubFixture.epub3Files(extra: [("META-INF/rights.xml", "<rights/>")])
        #expect(try package(files).isProtected)
    }

    @Test func sinfXMLEhProtecao() throws {
        let files = EpubFixture.epub3Files(extra: [("META-INF/sinf.xml", "<sinf/>")])
        #expect(try package(files).isProtected)
    }

    @Test func encryptionXMLIlegivelContaComoProtegido() throws {
        // Não dá para provar que é só ofuscação de fonte: na dúvida, protegido.
        #expect(try package(EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", "<encryption><oops>")])).isProtected)
        let semAlgoritmo = #"<encryption><EncryptedData><EncryptionMethod/></EncryptedData></encryption>"#
        #expect(try package(EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", semAlgoritmo)])).isProtected)
    }

    @Test func conteudoCifradoSemMetodoEhProtecao() throws {
        // Lista o que está cifrado sem dizer o algoritmo: não dá para provar que é só fonte, então é protegido.
        let ns = #"xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#""#
        let semMetodo = """
            <encryption \(ns)><enc:EncryptedData><enc:CipherData>
              <enc:CipherReference URI="OEBPS/Text/cap2.xhtml"/></enc:CipherData></enc:EncryptedData></encryption>
            """
        #expect(try package(EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", semMetodo)])).isProtected)

        // Um bloco de fonte não "perdoa" o bloco ao lado que não declara método.
        let misto = """
            <encryption \(ns)>
              <enc:EncryptedData><enc:EncryptionMethod Algorithm="\(embedding)"/>
                <enc:CipherData><enc:CipherReference URI="OEBPS/Fonts/f.otf"/></enc:CipherData></enc:EncryptedData>
              <enc:EncryptedData><enc:CipherData><enc:CipherReference URI="OEBPS/Text/cap2.xhtml"/></enc:CipherData></enc:EncryptedData>
            </encryption>
            """
        #expect(try package(EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", misto)])).isProtected)

        // `CipherReference` solto, fora de qualquer `EncryptedData`.
        let solto = "<encryption \(ns)><enc:CipherReference URI=\"OEBPS/Text/cap2.xhtml\"/></encryption>"
        #expect(try package(EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", solto)])).isProtected)
    }

    @Test func encryptionXMLSemNadaCifradoNaoEhProtecao() throws {
        #expect(try package(EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", "<encryption/>")])).isProtected == false)
    }

    @Test func algoritmoDeFonteComEspacosNasPontasContaComoOMesmo() throws {
        let files = EpubFixture.epub3Files(extra: [("META-INF/encryption.xml", encryption(["  \(embedding)\n", "\t\(adobeFonts) "]))])
        #expect(try package(files).isProtected == false)
    }

    // MARK: Layout fixo

    @Test func layoutFixoEhDetectado() throws {
        let fixed = EpubFixture.opf3(metadata: #"<meta property="rendition:layout">pre-paginated</meta>"#)
        #expect(try package(EpubFixture.epub3Files(opf: fixed)).isFixedLayout)
        let reflowable = EpubFixture.opf3(metadata: #"<meta property="rendition:layout">reflowable</meta>"#)
        #expect(try package(EpubFixture.epub3Files(opf: reflowable)).isFixedLayout == false)
    }

    @Test func layoutFixoDeUmSoItemNaoMarcaOLivroTodo() throws {
        let opf = EpubFixture.opf3(
            metadata: ##"<meta property="rendition:layout" refines="#c1">pre-paginated</meta>"##)
        #expect(try package(EpubFixture.epub3Files(opf: opf)).isFixedLayout == false)
    }
}
