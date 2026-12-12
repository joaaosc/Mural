import Foundation
import Testing

@testable import MuralBook

/// O servidor do leitor: só entrega o que o livro declara, dentro da raiz, com o tipo do manifesto e a política de conteúdo.
@Suite("Servidor do livro")
struct BookSchemeHandlerTests {
    private static let host = "livro-1"

    private func handler(
        extra: [(String, String)] = [], manifest: String = "", maxResourceSize: Int? = nil, maxChapterSize: Int? = nil
    ) throws -> BookSchemeHandler {
        let opf = EpubFixture.opf3(
            manifest: #"<item id="estilo" href="Styles/livro.css" media-type="text/css; charset=utf-8"/>"#
                + #"<item id="script" href="Text/malicioso.js" media-type="text/javascript"/>"# + manifest)
        let files =
            EpubFixture.epub3Files(opf: opf)
            + [
                ("OEBPS/Styles/livro.css", "p { color: red }"), ("OEBPS/Text/malicioso.js", "alert(1)"),
                ("OEBPS/fora-do-manifesto.xhtml", "<html/>"),
            ] + extra
        let archive = try EpubFixture.archive(files)
        let package = try EpubPackage(archive: archive)
        if let maxChapterSize {
            return BookSchemeHandler(host: Self.host, archive: archive, package: package, maxChapterSize: maxChapterSize)
        }
        if let maxResourceSize {
            return BookSchemeHandler(host: Self.host, archive: archive, package: package, maxResourceSize: maxResourceSize)
        }
        return BookSchemeHandler(host: Self.host, archive: archive, package: package)
    }

    private func get(_ handler: BookSchemeHandler, _ address: String, method: String = "GET") throws -> BookSchemeHandler.Response {
        handler.respond(method: method, url: try #require(URL(string: address)))
    }

    @Test("Capítulo do manifesto vem com o tipo do manifesto, e o caminho com espaço passa codificado")
    func servesManifestEntry() throws {
        let handler = try handler()
        let chapter = try get(handler, "mural-book://livro-1/OEBPS/Text/cap2.xhtml")
        #expect(chapter.statusCode == 200)
        #expect(chapter.contentType == "application/xhtml+xml")
        #expect(String(decoding: chapter.body, as: UTF8.self).contains("Dois"))
        let spaced = try #require(handler.url(for: "OEBPS/Text/cap 1.xhtml"))
        #expect(handler.respond(method: "GET", url: spaced).statusCode == 200)
        #expect(handler.entryPath(of: spaced) == "OEBPS/Text/cap 1.xhtml")
        // Parâmetro do tipo no manifesto sai; o tipo servido é o nome puro.
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Styles/livro.css").contentType == "text/css")
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Images/capa.jpg").contentType == "image/jpeg")
    }

    @Test(
        "Travessia crua ou codificada, caminho absoluto e barra invertida são recusados",
        arguments: [
            "mural-book://livro-1/../META-INF/container.xml",
            "mural-book://livro-1/OEBPS/../../etc/passwd",
            "mural-book://livro-1/%2e%2e/OEBPS/Text/cap2.xhtml",
            "mural-book://livro-1/OEBPS/%2E%2E/%2e%2e/x",
            "mural-book://livro-1//etc/passwd",
            "mural-book://livro-1/%2Fetc%2Fpasswd",
            "mural-book://livro-1/OEBPS%5CText%5Ccap2.xhtml",
            "mural-book://livro-1/OEBPS/Text/cap2.xhtml%00",
            "mural-book://livro-1/",
        ])
    func refusesTraversal(address: String) throws {
        let response = try get(try handler(), address)
        #expect(response.statusCode == 404)
        #expect(response.body.isEmpty)
    }

    @Test("Barra dupla e ponto no meio do caminho são normalizados para a entrada do manifesto")
    func normalizesSlashesAndDots() throws {
        let handler = try handler()
        #expect(try get(handler, "mural-book://livro-1/OEBPS//Text/cap2.xhtml").statusCode == 200)
        #expect(try get(handler, "mural-book://livro-1/OEBPS/./Text/../Text/cap2.xhtml").statusCode == 200)
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Text/%63ap2.xhtml").statusCode == 200)
    }

    @Test("Host de outro livro, outro esquema, porta ou usuário: 404")
    func refusesOtherHosts() throws {
        let handler = try handler()
        #expect(try get(handler, "mural-book://livro-2/OEBPS/Text/cap2.xhtml").statusCode == 404)
        #expect(try get(handler, "https://livro-1/OEBPS/Text/cap2.xhtml").statusCode == 404)
        #expect(try get(handler, "mural-book://livro-1:8080/OEBPS/Text/cap2.xhtml").statusCode == 404)
        #expect(try get(handler, "mural-book://eu@livro-1/OEBPS/Text/cap2.xhtml").statusCode == 404)
        #expect(handler.respond(method: "GET", url: nil).statusCode == 404)
    }

    @Test("Entrada fora do manifesto, o próprio OPF e tipo fora da lista (script) não saem")
    func refusesOutsideManifestAndUnlistedTypes() throws {
        let handler = try handler()
        #expect(try get(handler, "mural-book://livro-1/OEBPS/fora-do-manifesto.xhtml").statusCode == 404)
        #expect(try get(handler, "mural-book://livro-1/OEBPS/content.opf").statusCode == 404)
        #expect(try get(handler, "mural-book://livro-1/META-INF/container.xml").statusCode == 404)
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Text/malicioso.js").statusCode == 404)
    }

    @Test("Só GET: POST, HEAD e método ausente são recusados", arguments: ["POST", "HEAD", "PUT", "get", ""])
    func refusesOtherMethods(method: String) throws {
        #expect(try get(try handler(), "mural-book://livro-1/OEBPS/Text/cap2.xhtml", method: method).statusCode == 404)
    }

    @Test("Toda resposta leva a política de conteúdo, inclusive a recusa")
    func everyResponseCarriesCSP() throws {
        let handler = try handler()
        for address in ["mural-book://livro-1/OEBPS/Text/cap2.xhtml", "mural-book://livro-1/nada", "mural-book://outro/x"] {
            let response = try get(handler, address)
            #expect(response.headers["Content-Security-Policy"] == BookSchemeHandler.contentSecurityPolicy)
            #expect(response.headers["X-Content-Type-Options"] == "nosniff")
        }
        #expect(BookSchemeHandler.contentSecurityPolicy.hasPrefix("default-src 'none';"))
        #expect(BookSchemeHandler.contentSecurityPolicy.contains("base-uri 'self'; form-action 'none';"))
        #expect(!BookSchemeHandler.contentSecurityPolicy.contains("script-src"))
    }

    @Test("Entrada acima do teto não é lida")
    func refusesEntryAboveCap() throws {
        let handler = try handler(maxResourceSize: 5)
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Text/cap2.xhtml").statusCode == 404)
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Images/capa.jpg").statusCode == 404)
    }

    @Test("Capítulo acima do teto próprio não é servido nem aceito como documento; imagem do mesmo tamanho continua saindo")
    func refusesChapterAboveChapterCap() throws {
        // `cap2.xhtml` tem 37 bytes; com teto de capítulo de 5, o documento cai e a folha de estilo (16) e a imagem (10) seguem.
        let handler = try handler(maxChapterSize: 5)
        let chapter = "OEBPS/Text/cap2.xhtml"
        #expect(try get(handler, "mural-book://livro-1/\(chapter)").statusCode == 404)
        #expect(!handler.canServeDocument(at: chapter))
        let open = try self.handler()
        #expect(open.canServeDocument(at: chapter))
        #expect(!open.canServeDocument(at: "OEBPS/Styles/livro.css"), "folha de estilo não é documento")
        #expect(!open.canServeDocument(at: "OEBPS/fora-do-manifesto.xhtml"))
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Styles/livro.css").statusCode == 200)
        #expect(try get(handler, "mural-book://livro-1/OEBPS/Images/capa.jpg").statusCode == 200)
        #expect(BookSchemeHandler.maxChapterSize < ZipArchive.Limits.maxEntrySize)
    }

    // MARK: Navegação

    @Test("Navegação: só o livro aberto carrega; link clicado da web ou e-mail vai para o sistema; o resto é descartado")
    func navigationPolicy() throws {
        func decide(
            _ address: String, click: Bool = true, download: Bool = false, expected: Bool = false, chapter: Bool = true
        ) -> BookNavigationPolicy.Decision {
            BookNavigationPolicy.decide(
                url: URL(string: address), bookHost: "Livro-1", isLinkClick: click, isDownload: download, isExpectedLoad: expected,
                targetIsChapter: chapter)
        }
        #expect(decide("mural-book://livro-1/OEBPS/Text/cap2.xhtml#nota") == .allow, "clique num capítulo do livro")
        #expect(decide("mural-book://livro-2/OEBPS/Text/cap2.xhtml") == .cancel)
        #expect(decide("mural-book://livro-2/x.xhtml", click: false, expected: true) == .cancel, "outro livro nem se for esperado")
        #expect(decide("mural-book://livro-1/x.xhtml", download: true) == .cancel)
        let web = try #require(URL(string: "https://exemplo.com/a"))
        #expect(decide("https://exemplo.com/a") == .openExternally(web))
        #expect(decide("https://exemplo.com/a", click: false) == .cancel, "a página não abre nada sozinha")
        #expect(decide("mailto:autor@exemplo.com") == .openExternally(try #require(URL(string: "mailto:autor@exemplo.com"))))
        #expect(decide("file:///etc/passwd") == .cancel)
        #expect(decide("javascript:alert(1)") == .cancel)
        #expect(decide("about:blank") == .cancel)
        #expect(decide("tel:123") == .cancel)
        #expect(decide("https:///sem-host") == .cancel)
        #expect(
            BookNavigationPolicy.decide(
                url: nil, bookHost: "livro-1", isLinkClick: true, isDownload: false, isExpectedLoad: true, targetIsChapter: true)
                == .cancel)
    }

    @Test("Navegação que a própria página dispara (meta refresh) não carrega; só o capítulo esperado e o clique da pessoa")
    func pageInitiatedNavigationIsCancelled() {
        func decide(_ address: String, click: Bool = false, expected: Bool = false, chapter: Bool = true)
            -> BookNavigationPolicy.Decision
        {
            BookNavigationPolicy.decide(
                url: URL(string: address), bookHost: "livro-1", isLinkClick: click, isDownload: false, isExpectedLoad: expected,
                targetIsChapter: chapter)
        }
        let own = "mural-book://livro-1/OEBPS/Text/cap1.xhtml"
        #expect(decide(own) == .cancel, "refresh do capítulo para si mesmo, sem que o leitor tenha pedido")
        #expect(decide("mural-book://livro-1/OEBPS/Text/cap2.xhtml") == .cancel, "refresh para outro capítulo")
        #expect(decide(own, expected: true) == .allow, "o capítulo que o leitor mandou carregar")
        #expect(decide("mural-book://livro-1/OEBPS/Text/cap2.xhtml", click: true) == .allow, "clique da pessoa num capítulo")
        #expect(
            decide("mural-book://livro-1/OEBPS/Images/capa.jpg", click: true, chapter: false) == .cancel,
            "link para arquivo que não é capítulo: mediria outro documento e gravaria a posição errada")
    }

    // MARK: Paginação

    @Test("Total de páginas pela largura medida: o WebKit não conta a margem do fim")
    func pageCount() {
        // 15 colunas de 500 pt numa área de 1.000 (duas por vez), com 40 pt de margem no fim que não entram na medida.
        #expect(BookPagination.pageCount(scrollWidth: 7460, viewportWidth: 1000, pagesPerSpread: 2) == 15)
        #expect(BookPagination.pageCount(scrollWidth: 6960, viewportWidth: 1000, pagesPerSpread: 1) == 7)
        #expect(BookPagination.pageCount(scrollWidth: 7000, viewportWidth: 1000, pagesPerSpread: 1) == 7)
        // Capítulo curto: nunca menos que uma página dupla.
        #expect(BookPagination.pageCount(scrollWidth: 1000, viewportWidth: 1000, pagesPerSpread: 2) == 2)
        #expect(BookPagination.pageCount(scrollWidth: 300, viewportWidth: 1000, pagesPerSpread: 1) == 1)
        #expect(BookPagination.pageCount(scrollWidth: .nan, viewportWidth: 1000, pagesPerSpread: 1) == 1)
        #expect(BookPagination.pageCount(scrollWidth: 1000, viewportWidth: 0, pagesPerSpread: 2) == 2)
        #expect(BookPagination.pageCount(scrollWidth: 1e12, viewportWidth: 1, pagesPerSpread: 1) == BookPagination.maxPages)
        #expect(
            BookPagination.pageCount(scrollWidth: .greatestFiniteMagnitude, viewportWidth: 1, pagesPerSpread: 1) == BookPagination.maxPages)
        #expect(BookPagination.pageCount(scrollWidth: 1, viewportWidth: .leastNonzeroMagnitude, pagesPerSpread: 2) == 2)
    }

    @Test("Fração gravada e página restaurada: ida e volta exatas, e proporcionais quando o total muda")
    func fractionRoundTrip() {
        for count in [1, 2, 7, 31] {
            for page in 0..<count {
                let fraction = BookPagination.fraction(page: page, pageCount: count)
                #expect(BookPagination.page(forFraction: fraction, pageCount: count, pagesPerSpread: 1) == page)
            }
        }
        // Em duas páginas, a página 5 cai no começo da dupla 4–5.
        #expect(BookPagination.page(forFraction: 5.0 / 31, pageCount: 31, pagesPerSpread: 2) == 4)
        // O total dobrou (letra maior): metade do capítulo continua na metade.
        #expect(BookPagination.page(forFraction: 0.5, pageCount: 20, pagesPerSpread: 1) == 10)
        #expect(BookPagination.page(forFraction: 1, pageCount: 9, pagesPerSpread: 2) == 8)
        #expect(BookPagination.page(forFraction: .infinity, pageCount: 9, pagesPerSpread: 1) == 0)
        #expect(BookPagination.fraction(page: 3, pageCount: 0) == 0)
        #expect(BookPagination.page(forFraction: 1, pageCount: .max, pagesPerSpread: .max) < BookPagination.maxPages)
    }

    @Test("A página que contém um ponto do capítulo: trunca (a âncora fica na coluna dela) e para na última página")
    func pageContainingOffset() {
        // Colunas de 500 pt numa área de 1.000 (duas por vez): 15 páginas, duplas começando em 0, 2, 4…
        func page(_ offset: Double, per: Int = 2) -> Int {
            BookPagination.page(containingOffset: offset, viewportWidth: 1000, pagesPerSpread: per, pageCount: 15)
        }
        #expect(page(0) == 0)
        #expect(page(499) == 0)
        #expect(page(1000) == 2, "a coluna 3 começa na dupla 2–3")
        #expect(page(1499) == 2)
        #expect(page(3000.0000001) == 6, "erro de ponto flutuante não joga a âncora para a coluna anterior")
        #expect(page(2999.9999999) == 6)
        #expect(page(7000) == 14, "a última página (15) cai na dupla 14")
        #expect(page(1e9) == 14, "além do fim: a última dupla")
        #expect(page(1700, per: 1) == 1, "uma página por vez: colunas de 1.000 pt, o ponto 1.700 está na segunda (índice 1)")
        #expect(page(-50) == 0)
        #expect(page(.nan) == 0)
        #expect(BookPagination.page(containingOffset: 10, viewportWidth: 0, pagesPerSpread: 1, pageCount: 4) == 0)
        #expect(BookPagination.page(containingOffset: 10, viewportWidth: 1000, pagesPerSpread: 1, pageCount: 0) == 0)
        #expect(
            BookPagination.page(atScrollOffset: .greatestFiniteMagnitude, viewportWidth: 1, pagesPerSpread: .max, pageCount: .max)
                < BookPagination.maxPages)
        #expect(BookPagination.page(containingOffset: 1, viewportWidth: .leastNonzeroMagnitude, pagesPerSpread: 2, pageCount: 8) == 0)
        #expect(BookPagination.page(atScrollOffset: 0, viewportWidth: 1, pagesPerSpread: 1, pageCount: .min) == 0)
        #expect(
            BookPagination.move(forward: true, page: .max, pageCount: .max, pagesPerSpread: 2, chapter: .max, chapterCount: .max)
                == .none)
        #expect(
            BookPagination.move(forward: true, page: 0, pageCount: 10, pagesPerSpread: 1, chapter: 0, chapterCount: .max)
                == .page(1))
    }

    @Test("Refazer as colunas N vezes não move a leitura: a âncora só muda numa virada de página")
    func relayoutsDoNotDrift() {
        var anchor = BookReadingAnchor()
        anchor.record(page: 5, pageCount: 31)
        // A janela vai e volta: 31 → 30 → 29 → 31 → 33 → 31 …, sempre com a página que a âncora aponta.
        let counts = [30, 29, 31, 33, 28, 31, 30, 31, 29, 31]
        for count in counts {
            let page = anchor.page(pageCount: count, pagesPerSpread: 1)
            #expect(abs(Double(page) / Double(count) - 5.0 / 31) < 1.0 / Double(count), "a página fica perto da mesma fração")
        }
        #expect(anchor.page(pageCount: 31, pagesPerSpread: 1) == 5, "de volta ao layout original, a mesma página")
        #expect(anchor.fraction == 5.0 / 31, "a âncora não mudou com as refeitas")
        // O que a âncora evita: recalcular a fração da página arredondada a cada refeita recua a leitura.
        var drifting = 5
        var driftingCount = 31
        for count in counts {
            let fraction = BookPagination.fraction(page: drifting, pageCount: driftingCount)
            drifting = BookPagination.page(forFraction: fraction, pageCount: count, pagesPerSpread: 1)
            driftingCount = count
        }
        #expect(drifting < 5, "sem âncora a página recuou para \(drifting)")
    }

    @Test("Virar a página (ou chegar a um capítulo) move a âncora; página dupla cai no começo da dupla")
    func anchorFollowsRealTurns() {
        var anchor = BookReadingAnchor()
        #expect(anchor.page(pageCount: 10, pagesPerSpread: 2) == 0)
        anchor.record(page: 6, pageCount: 20)
        #expect(anchor.page(pageCount: 20, pagesPerSpread: 2) == 6)
        #expect(anchor.page(pageCount: 40, pagesPerSpread: 1) == 12, "texto maior: mesma fração, mais páginas")
        anchor.record(page: 0, pageCount: 0)
        #expect(anchor.fraction == 0)
    }

    @Test("Avançar e voltar passam de capítulo nas pontas e param no começo e no fim do livro")
    func moves() {
        func move(_ forward: Bool, page: Int, count: Int, per: Int = 1, chapter: Int = 1) -> BookPagination.Move {
            BookPagination.move(
                forward: forward, page: page, pageCount: count, pagesPerSpread: per, chapter: chapter, chapterCount: 3)
        }
        #expect(move(true, page: 0, count: 5) == .page(1))
        #expect(move(true, page: 4, count: 5) == .chapter(2, atEnd: false))
        #expect(move(false, page: 0, count: 5) == .chapter(0, atEnd: true))
        #expect(move(false, page: 3, count: 5) == .page(2))
        #expect(move(true, page: 2, count: 5, per: 2) == .page(4))
        #expect(move(true, page: 4, count: 5, per: 2) == .chapter(2, atEnd: false))
        #expect(move(false, page: 3, count: 5, per: 2) == .page(0), "a página 3 está na dupla 2–3")
        #expect(move(true, page: 4, count: 5, chapter: 2) == .none)
        #expect(move(false, page: 0, count: 5, chapter: 0) == .none)
    }

    @Test("Deslocamento horizontal de cada página dupla, e a página de um deslocamento")
    func scrollOffsets() {
        #expect(BookPagination.scrollOffset(page: 5, viewportWidth: 1000, pagesPerSpread: 2) == 2000)
        #expect(BookPagination.scrollOffset(page: 5, viewportWidth: 700, pagesPerSpread: 1) == 3500)
        #expect(BookPagination.page(atScrollOffset: 2000, viewportWidth: 1000, pagesPerSpread: 2, pageCount: 15) == 4)
        #expect(BookPagination.page(atScrollOffset: 1990, viewportWidth: 1000, pagesPerSpread: 2, pageCount: 15) == 4)
        #expect(BookPagination.page(atScrollOffset: 99_000, viewportWidth: 1000, pagesPerSpread: 2, pageCount: 15) == 14)
        #expect(BookPagination.page(atScrollOffset: -50, viewportWidth: 1000, pagesPerSpread: 1, pageCount: 3) == 0)
    }
}
