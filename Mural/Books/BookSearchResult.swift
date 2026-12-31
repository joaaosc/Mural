import Foundation
import MuralKit

/// De qual catálogo veio um resultado de busca de livros.
nonisolated enum BookSearchSource: String, Hashable, Sendable {
    /// Loja Apple Books (iTunes Search API — Rota A, preservada).
    case appleBooks
    /// Catálogo bibliográfico aberto Open Library (metadados CC0 — Rota B).
    case openLibrary
}

/// Um livro devolvido pela busca, já validado: o que a busca entrega e a folha mostra.
/// Na Rota A (`appleBooks`), os endereços só existem se passaram por `BookSearchDecoder` (`books.apple.com`).
/// Na Rota B (`openLibrary`), apenas a obra validada em `openlibrary.org` e metadados bibliográficos CC0 entram (sem capa de terceiro).
nonisolated struct BookSearchResult: Identifiable, Hashable, Sendable {
    /// Identificador estável na lista (`String` do `trackId` na loja ou chave `/works/OL…W` na Open Library).
    let id: String
    /// `trackId` da loja Apple Books; `nil` fora da loja.
    let storeID: Int?
    let source: BookSearchSource
    let title: String
    let author: String?
    /// Página do livro (`https://books.apple.com/…` ou `https://openlibrary.org/works/…`).
    let storeURL: URL
    /// Gêneros ou assuntos curtos do livro.
    let genres: [String]
    let releaseYear: Int?

    init(
        id: String,
        storeID: Int? = nil,
        source: BookSearchSource,
        title: String,
        author: String?,
        storeURL: URL,
        genres: [String] = [],
        releaseYear: Int? = nil
    ) {
        self.id = id
        self.storeID = storeID
        self.source = source
        self.title = title
        self.author = author
        self.storeURL = storeURL
        self.genres = genres
        self.releaseYear = releaseYear
    }

    /// Inicializador da Rota A (loja Apple Books), preservado para `BookSearchDecoder`, prévias e testes existentes.
    init(
        id: Int,
        title: String,
        author: String?,
        storeURL: URL,
        genres: [String],
        releaseYear: Int?
    ) {
        self.init(
            id: String(id), storeID: id, source: .appleBooks, title: title, author: author, storeURL: storeURL,
            genres: genres, releaseYear: releaseYear)
    }
}

nonisolated extension BookSearchResult {
    /// O cartão de livro que este resultado vira. Na Rota B não grava `artworkTemplate` nem `storeID` (apenas a referência
    /// bibliográfica e o autor, para a capa de tecido própria do Buvard).
    var appLinkDraft: AppLinkDraft {
        switch source {
        case .appleBooks:
            AppLinkDraft(
                app: .books, url: storeURL, title: title,
                book: AppLinkBook(author: author, storeID: storeID.map(String.init)))
        case .openLibrary:
            AppLinkDraft(
                app: .books, url: storeURL, title: title,
                book: author.map { AppLinkBook(author: $0) })
        }
    }

    /// Cópia com título e autor revisados pela pessoa antes de adicionar ao mural (ex.: corrigir acentuação da base aberta).
    func withEdited(title: String, author: String?) -> BookSearchResult {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAuthor = author?.trimmingCharacters(in: .whitespacesAndNewlines)
        return BookSearchResult(
            id: id,
            storeID: storeID,
            source: source,
            title: trimmedTitle.isEmpty ? self.title : String(trimmedTitle.prefix(300)),
            author: trimmedAuthor.flatMap { $0.isEmpty ? nil : String($0.prefix(300)) },
            storeURL: storeURL,
            genres: genres,
            releaseYear: releaseYear)
    }
}
