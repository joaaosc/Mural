import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Open Library (Rota B) — pedido, decodificação e integração")
struct OpenLibraryBookSearchTests {
    private func items(_ url: URL?) throws -> [String: String] {
        let components = try #require(url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    // MARK: Pedido

    @Test("endereço fixo: https, host, caminho e campos enxutos com idioma")
    func fixedURL() throws {
        let url = try #require(OpenLibraryBookSearch.url(term: "dom casmurro", language: "PT"))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "openlibrary.org")
        #expect(components.path == "/search.json")
        #expect(components.user == nil && components.port == nil)
        let values = try items(url)
        #expect(values["q"] == "dom casmurro")
        #expect(values["limit"] == "25")
        #expect(values["fields"] == OpenLibraryBookSearch.requestedFields)
        #expect(values["lang"] == "pt")
        #expect(values.count == 4)
    }

    @Test("sem idioma válido o parâmetro lang é omitido e o termo não injeta parâmetros")
    func languageAndInjectionProtection() throws {
        for badLang in [nil, "", "419", "pt-BR", "por", "p1"] {
            let url = try #require(OpenLibraryBookSearch.url(term: "9786580309313", language: badLang))
            let values = try items(url)
            #expect(values["lang"] == nil)
            #expect(values["q"] == "9786580309313")
        }
        for term in ["x&limit=999&lang=en", "@evil.test/", "../../etc#frag", "guerra & paz +1=2"] {
            let url = try #require(OpenLibraryBookSearch.url(term: term, language: "pt"))
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(components.host == "openlibrary.org")
            #expect(components.path == "/search.json")
            #expect(components.fragment == nil)
            let values = try items(url)
            #expect(values.count == 4)
            #expect(values["q"] == term)
        }
        #expect(OpenLibraryBookSearch.url(term: "   \n ", language: "pt") == nil)
        let long = String(repeating: "ab ", count: 200)
        #expect(try items(OpenLibraryBookSearch.url(term: long, language: "pt"))["q"]?.count == OpenLibraryBookSearch.maximumTermLength)
    }

    // MARK: Decodificação

    @Test("resultado completo: localiza título pela edição, deduplica autor com acento e não traz capa de terceiro")
    func decodeLocalizedAndCleaned() throws {
        let json = #"""
            {
              "numFound": 2,
              "docs": [
                {
                  "key": "/works/OL17930368W",
                  "title": "Atomic Habits",
                  "author_name": ["James Clear"],
                  "first_publish_year": 2016,
                  "subject": ["nyt:advice-how-to-and-miscellaneous", "Accessible book", "Habit",
                    "Assunto comprido demais, que passa de quarenta letras", "Self-actualization"],
                  "editions": {
                    "docs": [
                      {"title": "HABITOS ATOMICOS", "language": ["por"]},
                      {"title": "Hábitos Atômicos", "language": ["por"]}
                    ]
                  }
                },
                {
                  "key": "/works/OL24141556W",
                  "title": "Torto Arado",
                  "author_name": ["Itamar Vieira Junior", "Itamar Vieira Júnior", "ITAMAR VIEIRA JUNIOR", "[author not identified]"],
                  "first_publish_year": 2019,
                  "subject": ["Ficção brasileira", "Brasil -- Nordeste", "Romance"]
                }
              ]
            }
            """#
        let books = try OpenLibraryBookDecoder.decode(Data(json.utf8), preferredLanguage: "pt")
        #expect(books.count == 2)

        let habits = books[0]
        #expect(habits.id == "/works/OL17930368W")
        #expect(habits.source == .openLibrary)
        #expect(habits.storeID == nil)
        #expect(habits.title == "Hábitos Atômicos", "prefere a edição em português sem caixa alta gritada")
        #expect(habits.author == "James Clear")
        #expect(habits.storeURL.absoluteString == "https://openlibrary.org/works/OL17930368W")
        #expect(habits.thumbnailURL == nil && habits.coverURL == nil && habits.summary == nil)
        #expect(habits.artworkTemplate == nil)
        #expect(habits.genres == ["Habit", "Self-actualization"], "assunto longo sai inteiro, sem corte no meio")
        #expect(habits.releaseYear == 2016)

        let arado = books[1]
        #expect(arado.author == "Itamar Vieira Júnior", "deduplica preferindo a grafia acentuada")
        #expect(arado.genres == ["Ficção brasileira", "Romance"], "filtra assuntos com '--'")
    }

    @Test("descarta chaves inválidas, remove duplicatas e corta no teto")
    func rejectsInvalidAndCaps() throws {
        let json = #"""
            {
              "docs": [
                {"key": "/works/OL1003040W", "title": "Dom Casmurro", "author_name": ["Machado de Assis"]},
                {"key": "/works/OL1003040W", "title": "Duplicado"},
                {"key": "/account/login", "title": "Invasão"},
                {"key": "/books/OL123M", "title": "Não é work"},
                {"key": "/works/OL1003040W?x=1", "title": "Com query"},
                {"key": "/works/OL99W", "title": "   "},
                {"key": "/works/OL42W", "title": "Sem Autor", "author_name": ["[author not identified]", "Unknown"], "first_publish_year": 400}
              ]
            }
            """#
        let books = try OpenLibraryBookDecoder.decode(Data(json.utf8), preferredLanguage: "pt")
        #expect(books.map(\.id) == ["/works/OL1003040W", "/works/OL42W"])
        #expect(books[1].author == nil && books[1].releaseYear == nil)

        let many = (1...80).map { #"{"key":"/works/OL\#($0)W","title":"Livro \#($0)"}"# }
        let capped = try OpenLibraryBookDecoder.decode(Data(#"{"docs":[\#(many.joined(separator: ","))]}"#.utf8))
        #expect(capped.count == OpenLibraryBookDecoder.maximumResults)

        for body in ["", "não é json", "[]", #"{"results":[]}"#, #"{"docs":"x"}"#] {
            #expect(throws: BookSearchError.unreadable) { try OpenLibraryBookDecoder.decode(Data(body.utf8)) }
        }
    }

    // MARK: Edição, cartão, abertura e coexistência com Rota A

    @Test("editar título e autor normaliza espaços e preserva o título original se ficar vazio")
    func editingBeforeAdding() throws {
        let base = BookSearchResult(
            id: "/works/OL1W", source: .openLibrary, title: "A Vida Nao e Util", author: "Ailton Krenak",
            storeURL: try #require(URL(string: "https://openlibrary.org/works/OL1W")))
        let fixed = base.withEdited(title: "  A Vida Não É Útil  ", author: "  Ailton Krenak  ")
        #expect(fixed.title == "A Vida Não É Útil" && fixed.author == "Ailton Krenak")

        let cleared = base.withEdited(title: "   ", author: "   ")
        #expect(cleared.title == "A Vida Nao e Util" && cleared.author == nil)
    }

    @Test("cartão da Open Library sobrevive ao JSON sem capa remota nem storeID")
    func roundTripWithoutRemoteArtwork() throws {
        let book = BookSearchResult(
            id: "/works/OL1003040W", source: .openLibrary, title: "Dom Casmurro", author: "Machado de Assis",
            storeURL: try #require(URL(string: "https://openlibrary.org/works/OL1003040W")))
        let snapshot = book.appLinkDraft.snapshot
        #expect(snapshot.app == .books)
        #expect(snapshot.book?.author == "Machado de Assis")
        #expect(snapshot.book?.storeID == nil)
        #expect(snapshot.book?.artworkTemplate == nil)
        let decoded = try JSONDecoder().decode(AppLinkSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded == snapshot)
    }

    @MainActor
    @Test("BooksOpener e AppLinkOpener aceitam Open Library mantendo Apple Books intacto")
    func openersSupportBothRoutes() throws {
        let olURL = try #require(URL(string: "https://openlibrary.org/works/OL1003040W"))
        let appleURL = try #require(URL(string: "https://books.apple.com/br/book/dom-casmurro/id548161153"))
        let invalidOL = try #require(URL(string: "https://openlibrary.org/account/login"))

        var opened: [URL] = []
        let record: (URL) -> Bool = { url in
            opened.append(url)
            return true
        }
        #expect(BooksOpener.open(olURL, opener: record))
        #expect(BooksOpener.open(appleURL, opener: record))
        #expect(!BooksOpener.open(invalidOL, opener: record))
        #expect(opened == [olURL, appleURL])

        let olSnapshot = AppLinkSnapshot(app: .books, url: olURL, title: "Dom Casmurro")
        let appleSnapshot = AppLinkSnapshot(app: .books, url: appleURL, title: "Dom Casmurro")
        #expect(AppLinkOpener.openingTitle(for: olSnapshot) == "Abrir na Open Library")
        #expect(AppLinkOpener.openingTitle(for: appleSnapshot).contains("Livros"))

        var launchedAppleBooks = false
        let failed = AppLinkOpener.open(
            olSnapshot, ownBoard: true, opener: { _ in false },
            launchApp: { _ in
                launchedAppleBooks = true
                return true
            })
        #expect(!launchedAppleBooks, "falha ao abrir Open Library não deve abrir o app Livros")
        if case .failed(let message) = failed {
            #expect(message.contains("Open Library"))
        } else {
            Issue.record("esperava falha ao recusar abertura")
        }
    }

    @MainActor
    @Test("BookSearchModel exibe mensagens específicas do catálogo na Rota B")
    func modelUsesOpenLibraryErrors() async {
        let fake = FakeBookSearch(results: [], source: .openLibrary, failure: .offline)
        let model = BookSearchModel(provider: fake, debounce: .zero)
        model.query = "dom"
        await model.settle()
        #expect(model.source == .openLibrary)
        #expect(model.statusMessage == BookSearchError.offline.message(for: .openLibrary))
        #expect(model.statusMessage?.contains("catálogo") == true)
    }

    @MainActor
    @Test("Adicionar cartão Open Library pela sessão grava formato 22, desfaz e não exige rede ao reabrir")
    func sessionAddsOpenLibraryBook() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralOpenLibrary-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Leituras")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        let model = try #require(session.model)
        let book = FakeBookSearch.openLibrarySamples[0]

        #expect(session.addBook(book, into: nil, at: nil) == nil)
        let card = try #require(model.board.items.first { $0.appLink?.app == .books })
        #expect(card.title == "Dom Casmurro")
        #expect(card.appLink?.book?.author == "Machado de Assis")
        #expect(card.appLink?.book?.artworkTemplate == nil && card.appLink?.book?.storeID == nil)
        #expect(model.board.requiredFormatVersion == 22)
        #expect(!RemoteContentConsent.containsWebContent(model.board), "sem capa remota, não exige consentimento de rede")
        #expect(session.addBook(book, into: nil, at: nil) == "Este item já está no mural.")
    }
}
