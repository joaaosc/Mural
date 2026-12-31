import Foundation

/// Lê a resposta da loja. A resposta é dado de fora: cada campo é conferido sozinho, e um resultado ruim some sem derrubar os
/// outros. Só `JSONSerialization`, sem `Codable`, justamente para que um campo com tipo errado não invalide o resultado inteiro.
nonisolated enum BookSearchDecoder {
    /// Resultados lidos no máximo (o pedido já limita a 25; isto protege de uma resposta que ignore o limite).
    static let maximumResults = 50
    private static let maximumTitleLength = 300
    /// Gêneros genéricos que a loja acrescenta a todo livro.
    private static let genericGenres: Set<String> = ["livros", "books"]

    /// - Throws: `BookSearchError.unreadable` se o corpo não for um objeto JSON com a lista `results`.
    static func decode(_ data: Data) throws -> [BookSearchResult] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let results = root["results"] as? [Any]
        else { throw BookSearchError.unreadable }
        return results.prefix(maximumResults).compactMap { ($0 as? [String: Any]).flatMap(result(from:)) }
    }

    private static func result(from raw: [String: Any]) -> BookSearchResult? {
        guard let id = raw["trackId"] as? Int, id > 0,
            let title = text(raw["trackName"], limit: maximumTitleLength),
            let storeURL = (raw["trackViewUrl"] as? String).flatMap(URL.init(string:)), isBooksStoreURL(storeURL)
        else { return nil }
        return BookSearchResult(
            id: id, title: title, author: text(raw["artistName"], limit: maximumTitleLength), storeURL: storeURL,
            genres: genres(raw["genres"]), releaseYear: year(raw["releaseDate"]))
    }

    private static func text(_ value: Any?, limit: Int) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return String(text.prefix(limit))
    }

    private static func genres(_ value: Any?) -> [String] {
        (value as? [Any] ?? []).compactMap { text($0, limit: 80) }.filter { !genericGenres.contains($0.lowercased()) }
    }

    /// O ano das primeiras quatro letras de `2012-07-25T07:00:00Z`: não depende de fuso nem de formatador.
    private static func year(_ value: Any?) -> Int? {
        guard let prefix = (value as? String)?.prefix(4), prefix.allSatisfy(\.isASCII), let year = Int(prefix), year >= 1000 else {
            return nil
        }
        return year
    }

    // MARK: Endereços

    /// A página do livro: `https` no host exato `books.apple.com`, sem usuário nem porta.
    static func isBooksStoreURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return components.scheme?.lowercased() == "https" && components.host?.lowercased() == "books.apple.com"
            && components.user == nil && components.password == nil && components.port == nil
    }
}
