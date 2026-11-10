import Foundation

/// Lê a resposta da loja. A resposta é dado de fora: cada campo é conferido sozinho, e um resultado ruim some sem derrubar os
/// outros. Só `JSONSerialization`, sem `Codable`, justamente para que um campo com tipo errado não invalide o resultado inteiro.
nonisolated enum BookSearchDecoder {
    /// Resultados lidos no máximo (o pedido já limita a 25; isto protege de uma resposta que ignore o limite).
    static let maximumResults = 50
    private static let maximumTitleLength = 300
    private static let maximumSummaryLength = 1_000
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
        let covers = coverURLs(thumbnail: (raw["artworkUrl100"] as? String).flatMap(URL.init(string:)))
        return BookSearchResult(
            id: id, title: title, author: text(raw["artistName"], limit: maximumTitleLength), storeURL: storeURL,
            thumbnailURL: covers.thumbnail, coverURL: covers.cover,
            summary: (raw["description"] as? String).flatMap { text(plainText(fromHTML: $0), limit: maximumSummaryLength) },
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

    /// Imagem da loja: `https` em `mzstatic.com` ou subdomínio (`is1-ssl.mzstatic.com`), sem usuário nem porta.
    static func isStoreArtworkURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == "https", let host = components.host?.lowercased(),
            host == "mzstatic.com" || host.hasSuffix(".mzstatic.com"),
            components.user == nil, components.password == nil, components.port == nil
        else { return false }
        return true
    }

    /// As duas capas a partir do `artworkUrl100`: a mesma e a grande (`100x100bb` → `600x600bb` no último trecho do caminho).
    /// Endereço fora de `isStoreArtworkURL` não vira capa nenhuma.
    static func coverURLs(thumbnail: URL?) -> (thumbnail: URL?, cover: URL?) {
        guard let thumbnail, isStoreArtworkURL(thumbnail) else { return (nil, nil) }
        guard var components = URLComponents(url: thumbnail, resolvingAgainstBaseURL: false),
            let range = components.path.range(of: "100x100bb", options: .backwards),
            !components.path[range.upperBound...].contains("/")
        else { return (thumbnail, thumbnail) }
        components.path.replaceSubrange(range, with: "600x600bb")
        return (thumbnail, components.url ?? thumbnail)
    }

    // MARK: Texto

    private static let namedEntities = ["quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " ", "amp": "&"]

    /// A descrição da loja vem em HTML (`<b>`, `<br />`, `&amp;`, `&#xa0;`): tira as marcas, decifra as entidades e junta os
    /// espaços. Entidade desconhecida fica como veio. As entidades são lidas depois das marcas, e numa passada só, para que
    /// `&lt;b&gt;` continue sendo texto.
    static func plainText(fromHTML html: String) -> String {
        let breaks = html.replacingOccurrences(
            of: #"<\s*/?\s*(br|p|div|li|ul|ol|h[1-6])\b[^>]*>"#, with: " ", options: [.regularExpression, .caseInsensitive])
        let stripped = breaks.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        let decoded = stripped.replacing(/&(#[xX][0-9A-Fa-f]{1,6}|#[0-9]{1,7}|[A-Za-z]{2,8});/) { match -> String in
            let body = match.output.1
            guard body.hasPrefix("#") else { return namedEntities[String(body)] ?? "&\(body);" }
            let digits = body.dropFirst()
            let isHex = digits.first == "x" || digits.first == "X"
            guard let value = UInt32(isHex ? digits.dropFirst() : digits, radix: isHex ? 16 : 10), let scalar = Unicode.Scalar(value)
            else { return "" }
            return String(Character(scalar))
        }
        return decoded.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
