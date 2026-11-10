import Foundation

/// Um livro da loja, já validado: o que a busca devolve e a folha mostra. Os endereços só existem aqui se passaram pela
/// checagem do `BookSearchDecoder` (loja `https` do Livros; capa `https` em `mzstatic.com`).
nonisolated struct BookSearchResult: Identifiable, Hashable, Sendable {
    /// `trackId` da loja.
    let id: Int
    let title: String
    let author: String?
    /// Página do livro no Livros (`https://books.apple.com/…`).
    let storeURL: URL
    /// Capa pequena (100 pt de lado), para a lista.
    let thumbnailURL: URL?
    /// Capa grande (600 pt de lado), para a prévia.
    let coverURL: URL?
    /// Descrição em texto puro, sem as marcas HTML da loja.
    let summary: String?
    /// Gêneros do livro, sem o genérico "Livros".
    let genres: [String]
    let releaseYear: Int?
}
