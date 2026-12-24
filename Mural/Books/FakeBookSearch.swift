#if DEBUG || MURAL_TEST_SUPPORT
import Foundation

/// A busca de livros sem rede: devolve sempre a mesma lista. Serve aos testes (com atraso e falha programáveis, e o registro das
/// consultas) e às prévias.
actor FakeBookSearch: BookSearchProviding {
    /// Toda consulta que chegou, na ordem, mesmo as que foram canceladas depois.
    private(set) var terms: [String] = []
    /// As consultas que chegaram ao fim sem serem canceladas.
    private(set) var finishedTerms: [String] = []
    let source: BookSearchSource
    private var results: [BookSearchResult]
    private var delay: Duration
    private var failure: BookSearchError?

    init(
        results: [BookSearchResult] = FakeBookSearch.samples, source: BookSearchSource = .appleBooks, delay: Duration = .zero,
        failure: BookSearchError? = nil
    ) {
        self.results = results
        self.source = source
        self.delay = delay
        self.failure = failure
    }

    func setResults(_ results: [BookSearchResult]) { self.results = results }
    func setDelay(_ delay: Duration) { self.delay = delay }
    func setFailure(_ failure: BookSearchError?) { self.failure = failure }

    func search(_ term: String) async throws -> [BookSearchResult] {
        terms.append(term)
        if delay > .zero { try await Task.sleep(for: delay) }
        try Task.checkCancellation()
        finishedTerms.append(term)
        if let failure { throw failure }
        return results
    }

    /// Três livros para os testes e as prévias: com todos os campos, sem autor nem capa, e com um título longo.
    static let samples: [BookSearchResult] = [
        BookSearchResult(
            id: 548_161_153, title: "Dom Casmurro", author: "Machado de Assis",
            storeURL: URL(string: "https://books.apple.com/br/book/dom-casmurro/id548161153")!,
            thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/aa/bb/Dom_Casmurro.jpg/100x100bb.jpg"),
            coverURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Publication/v4/aa/bb/Dom_Casmurro.jpg/600x600bb.jpg"),
            summary:
                "Uma das maiores obras da literatura brasileira e mundial. Dom Casmurro é considerado por muitos a obra prima de Machado de Assis e é referência obrigatória na nossa literatura.",
            genres: ["Ficção literária", "Ficção e literatura"], releaseYear: 2012),
        BookSearchResult(
            id: 1_144_116_932, title: "Memórias Póstumas de Brás Cubas", author: "Machado de Assis",
            storeURL: URL(string: "https://books.apple.com/br/book/memorias-postumas-de-bras-cubas/id1144116932")!,
            thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Publication122/v4/cc/dd/capa.png/100x100bb.jpg"),
            coverURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/Publication122/v4/cc/dd/capa.png/600x600bb.jpg"),
            summary: "Romance publicado pela primeira vez em 1881, com o defunto autor que conta a vida depois de morto.",
            genres: ["Romance"], releaseYear: 2016),
        BookSearchResult(
            id: 42, title: "Um Título Muito Longo Que Não Cabe em Uma Linha Só da Capa de Tecido", author: nil,
            storeURL: URL(string: "https://books.apple.com/br/book/titulo-longo/id42")!, thumbnailURL: nil, coverURL: nil,
            summary: nil, genres: [], releaseYear: nil),
    ]

    /// Exemplos da Rota B (Open Library, metadados CC0, sem capa de terceiro).
    static let openLibrarySamples: [BookSearchResult] = [
        BookSearchResult(
            id: "/works/OL1003040W", source: .openLibrary, title: "Dom Casmurro", author: "Machado de Assis",
            storeURL: URL(string: "https://openlibrary.org/works/OL1003040W")!, genres: ["Ficção literária"], releaseYear: 1899),
        BookSearchResult(
            id: "/works/OL24141556W", source: .openLibrary, title: "Torto Arado", author: "Itamar Vieira Júnior",
            storeURL: URL(string: "https://openlibrary.org/works/OL24141556W")!, genres: ["Romance"], releaseYear: 2019),
    ]
}
#endif
