import Foundation
import MuralKit

/// Lê a resposta da Open Library (`/search.json`). Como todo dado de fora, cada campo é validado sozinho via `JSONSerialization`
/// para que um registro incompleto ou malformado não invalide os outros.
nonisolated enum OpenLibraryBookDecoder {
    /// Resultados lidos no máximo (o pedido já limita a 25; isto protege de uma resposta que ignore o limite).
    static let maximumResults = 50
    private static let maximumTitleLength = 300
    private static let maximumAuthorLength = 300
    private static let maximumAuthors = 3
    private static let maximumGenres = 2
    private static let maximumGenreLength = 40
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    /// Entradas comunitárias conhecidas na Open Library que não representam o nome de uma pessoa autora.
    private static let ignoredAuthors: Set<String> = [
        "[author not identified]", "author not identified", "unknown", "unknown author", "anonymous", "various", "various authors",
        "n/a", "none", "s.n.",
    ]

    /// Assuntos operacionais internos do Internet Archive que não descrevem o gênero da obra.
    private static let ignoredSubjectPrefixes = [
        "nyt:", "place:", "person:", "time:", "accessible book", "protected daisy", "in library", "internet archive",
        "lending library", "overdrive", "open library", "reading level", "award:", "series:",
    ]

    /// - Throws: `BookSearchError.unreadable` se o corpo não for um objeto JSON com a lista `docs`.
    static func decode(_ data: Data, preferredLanguage: String? = nil) throws -> [BookSearchResult] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let docs = root["docs"] as? [Any]
        else { throw BookSearchError.unreadable }
        let languageCodes = editionLanguageCodes(for: preferredLanguage)
        var seen = Set<String>()
        var output: [BookSearchResult] = []
        for raw in docs {
            guard output.count < maximumResults else { break }
            guard let item = (raw as? [String: Any]).flatMap({ result(from: $0, preferredLanguages: languageCodes) }),
                seen.insert(item.id).inserted
            else { continue }
            output.append(item)
        }
        return output
    }

    private static func result(from raw: [String: Any], preferredLanguages: Set<String>) -> BookSearchResult? {
        guard let key = sanitizedWorkKey(raw["key"]),
            let workURL = URL(string: "https://openlibrary.org\(key)"),
            AppLinkClassifier.isOpenLibraryBookURL(workURL),
            let workTitle = text(raw["title"], limit: maximumTitleLength)
        else { return nil }
        let title = localizedTitle(from: raw["editions"], fallback: workTitle, preferredLanguages: preferredLanguages)
        return BookSearchResult(
            id: key,
            storeID: nil,
            source: .openLibrary,
            title: title,
            author: cleanedAuthors(raw["author_name"]),
            storeURL: workURL,
            thumbnailURL: nil,
            coverURL: nil,
            summary: nil,
            genres: cleanedGenres(raw["subject"]),
            releaseYear: year(raw["first_publish_year"]))
    }

    /// Aceita apenas `/works/OL<1..20 dígitos>W`, sem query, fragmento ou segmentos extras.
    static func sanitizedWorkKey(_ value: Any?) -> String? {
        guard let raw = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
            raw.hasPrefix("/works/OL"), raw.hasSuffix("W")
        else { return nil }
        let digits = raw.dropFirst("/works/OL".count).dropLast()
        guard (1...20).contains(digits.utf8.count), digits.utf8.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        return raw
    }

    // MARK: Título localizado

    /// Prefere o título da edição no idioma do usuário (ex.: `"Hábitos Atômicos"` em vez de `"Atomic Habits"`), evitando
    /// trocar por um título todo em maiúsculas quando o original já tem capitalização normal.
    private static func localizedTitle(from editions: Any?, fallback: String, preferredLanguages: Set<String>) -> String {
        guard !preferredLanguages.isEmpty,
            let container = editions as? [String: Any],
            let docs = container["docs"] as? [Any]
        else { return fallback }
        for entry in docs {
            guard let doc = entry as? [String: Any],
                let title = text(doc["title"], limit: maximumTitleLength),
                matchesLanguage(doc["language"], preferred: preferredLanguages)
            else { continue }
            if isAllUppercase(title), !isAllUppercase(fallback) { continue }
            return title
        }
        return fallback
    }

    private static func matchesLanguage(_ value: Any?, preferred: Set<String>) -> Bool {
        guard let languages = value as? [Any] else { return false }
        return languages.contains { entry in
            guard let code = (entry as? String)?.lowercased() else { return false }
            return preferred.contains(code)
        }
    }

    /// Mapeia o código ISO 639-1 (2 letras) para os códigos ISO 639-2 (3 letras) usados na Open Library.
    static func editionLanguageCodes(for code: String?) -> Set<String> {
        switch code?.lowercased() {
        case "pt": ["por"]
        case "en": ["eng"]
        case "es": ["spa"]
        case "de": ["ger", "deu"]
        case "fr": ["fre", "fra"]
        case "it": ["ita"]
        default: []
        }
    }

    // MARK: Autores e metadados

    /// Remove placeholders comunitários e deduplica nomes equivalentes (ex.: `"Itamar Vieira Junior"` e `"Itamar Vieira Júnior"`),
    /// preferindo a grafia com acentuação e sem caixa alta gritada.
    static func cleanedAuthors(_ value: Any?) -> String? {
        guard let names = value as? [Any] else { return nil }
        var orderedKeys: [String] = []
        var bestByKey: [String: String] = [:]
        for entry in names {
            guard let raw = text(entry, limit: maximumAuthorLength) else { continue }
            let normalized = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: posixLocale)
            guard !ignoredAuthors.contains(normalized) else { continue }
            if let existing = bestByKey[normalized] {
                if isBetterAuthorVariant(raw, than: existing) { bestByKey[normalized] = raw }
            } else {
                orderedKeys.append(normalized)
                bestByKey[normalized] = raw
            }
        }
        let chosen = orderedKeys.prefix(maximumAuthors).compactMap { bestByKey[$0] }
        guard !chosen.isEmpty else { return nil }
        return String(chosen.joined(separator: ", ").prefix(maximumAuthorLength))
    }

    private static func isBetterAuthorVariant(_ candidate: String, than existing: String) -> Bool {
        let candidateAllCaps = isAllUppercase(candidate)
        let existingAllCaps = isAllUppercase(existing)
        if candidateAllCaps != existingAllCaps { return !candidateAllCaps }
        return nonASCIICount(candidate) > nonASCIICount(existing)
    }

    private static func nonASCIICount(_ text: String) -> Int {
        text.unicodeScalars.count(where: { !$0.isASCII })
    }

    private static func isAllUppercase(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        guard !letters.isEmpty else { return false }
        return text == text.localizedUppercase && text != text.localizedLowercase
    }

    private static func cleanedGenres(_ value: Any?) -> [String] {
        guard let subjects = value as? [Any] else { return [] }
        var seen = Set<String>()
        var output: [String] = []
        for entry in subjects {
            guard output.count < maximumGenres else { break }
            guard let item = text(entry, limit: maximumGenreLength + 1),
                item.count <= maximumGenreLength,
                !item.contains("--"), !item.contains("[")
            else { continue }
            let lowered = item.lowercased()
            if ignoredSubjectPrefixes.contains(where: { lowered.hasPrefix($0) }) { continue }
            if seen.insert(lowered).inserted { output.append(item) }
        }
        return output
    }

    private static func year(_ value: Any?) -> Int? {
        guard let number = value as? Int, (1000...2100).contains(number) else { return nil }
        return number
    }

    private static func text(_ value: Any?, limit: Int) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return String(text.prefix(limit))
    }
}
