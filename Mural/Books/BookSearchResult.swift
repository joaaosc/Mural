import Foundation
import MuralKit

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

extension BookSearchResult {
    /// O molde `…/{w}x{h}bb.{f}` da capa, como o da música, para o cartão guardar e pedir a imagem no tamanho que quiser. A loja
    /// entrega a capa pequena como `…/100x100bb.jpg`; qualquer outro formato de nome fica sem molde (o cartão nasce com o tecido).
    var artworkTemplate: String? {
        guard let thumbnailURL, BookSearchDecoder.isStoreArtworkURL(thumbnailURL) else { return nil }
        let text = thumbnailURL.absoluteString
        guard let range = text.range(of: "/100x100bb.jpg", options: [.backwards, .caseInsensitive]), range.upperBound == text.endIndex
        else { return nil }
        return text.replacingCharacters(in: range, with: "/{w}x{h}bb.{f}")
    }

    /// O cartão do Livros que este resultado vira: o endereço da loja, o título e o que a busca já sabe (autor, capa, número).
    var appLinkDraft: AppLinkDraft {
        AppLinkDraft(
            app: .books, url: storeURL, title: title,
            book: AppLinkBook(author: author, artworkTemplate: artworkTemplate, storeID: String(id)))
    }
}
