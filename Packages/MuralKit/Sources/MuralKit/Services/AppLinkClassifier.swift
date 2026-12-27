import Foundation

/// Reconhece os links que os apps da Apple dão em "Compartilhar › Copiar Link" (Notas, Atalhos, Mapas, Calendário, Tempo, Livros) e tira deles
/// o que já dá para mostrar sem rede.
///
/// O link pode vir de qualquer lugar (área de transferência, pacote de outra pessoa, iCloud): o host é comparado inteiro, em minúsculas
/// (`maps.apple.com.evil.com` não passa), só `https` vale entre os endereços da web e os textos tirados do link têm teto.
public enum AppLinkClassifier {
    static let maximumTitleLength = 200
    static let maximumDetailLength = 500

    /// O rascunho do cartão, ou `nil` quando o endereço não é de um desses apps. `title` é o nome que veio junto (por exemplo, o
    /// `public.url-name` da área de transferência).
    public static func classify(_ url: URL, title: String? = nil) -> AppLinkDraft? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let scheme = components.scheme?.lowercased()
        else { return nil }
        let host = components.host?.lowercased()
        let query = queryValues(of: components)
        let given = clipped(title, to: maximumTitleLength)

        switch scheme {
        case "applenotes", "notes":
            return AppLinkDraft(
                app: .notes, url: url,
                title: given
                    ?? String(
                        localized: "Nota", bundle: #bundle, comment: "Título padrão de um link do app Notas sem título."))
        case "shortcuts":
            guard host == "run-shortcut" || host == "open-shortcut", let name = clipped(query["name"], to: maximumTitleLength)
            else { return nil }
            return AppLinkDraft(app: .shortcuts, url: url, title: name)
        case "weather":
            return weather(url, query: query, title: given)
        case "ical", "webcal":
            return AppLinkDraft(app: .calendar, url: url, title: given ?? AppLinkApp.calendar.displayName)
        case "https":
            return web(url, host: host, path: components.path, query: query, title: given)
        default:
            return nil
        }
    }

    /// Se o endereço é de um dos apps reconhecidos.
    public static func isAppLink(_ url: URL) -> Bool {
        classify(url) != nil
    }

    // MARK: Por app

    private static func web(_ url: URL, host: String?, path: String, query: [String: String], title: String?) -> AppLinkDraft? {
        switch host {
        case "www.icloud.com", "icloud.com":
            if path.hasPrefix("/notes") {
                return AppLinkDraft(
                    app: .notes, url: url,
                    title: title
                        ?? String(
                            localized: "Nota", bundle: #bundle, comment: "Título padrão de um link do app Notas sem título."))
            }
            if path.hasPrefix("/shortcuts/") {
                return AppLinkDraft(
                    app: .shortcuts, url: url,
                    title: title
                        ?? String(
                            localized: "Atalho do iCloud", bundle: #bundle,
                            comment: "Título padrão de um link de atalho compartilhado no iCloud sem título."))
            }
            return nil
        case "maps.apple.com":
            return maps(url, query: query, title: title)
        case "maps.apple":
            // Link curto (`/p/<id>`): resolvido apenas em RAM ao exibir o mapa; título só se fornecido junto com o link.
            return path.hasPrefix("/p/")
                ? AppLinkDraft(
                    app: .maps, url: url, title: title ?? AppLinkApp.maps.displayName,
                    map: AppLinkMap(origin: .userProvided), titleSetByUser: title != nil)
                : nil
        case "weather.apple.com":
            return weather(url, query: query, title: title)
        case "books.apple.com":
            return books(url, path: path, title: title)
        case "openlibrary.org", "www.openlibrary.org":
            return openLibraryBook(url, title: title)
        default:
            return nil
        }
    }

    /// Indica se o endereço é uma página pública de obra (`/works/OL…W`) ou edição (`/books/OL…M`) na Open Library, em `https`,
    /// sem usuário nem porta.
    public static func isOpenLibraryBookURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == "https",
            let host = components.host?.lowercased(),
            host == "openlibrary.org" || host == "www.openlibrary.org",
            components.user == nil, components.password == nil, components.port == nil
        else { return false }
        // Só `/works/OL…W` ou `/works/OL…W/<nome>`: `..`, `%2e%2e` ou mais um nível levariam o navegador a outra página do site.
        let segments = components.path.split(separator: "/")
        guard (2...3).contains(segments.count), !segments.contains(where: { $0.allSatisfy { $0 == "." } }) else { return false }
        let kind = segments[0].lowercased()
        let expectedSuffix: Character
        switch kind {
        case "works": expectedSuffix = "W"
        case "books": expectedSuffix = "M"
        default: return false
        }
        let identifier = segments[1]
        guard identifier.hasPrefix("OL"), identifier.last == expectedSuffix else { return false }
        let digits = identifier.dropFirst(2).dropLast()
        return (1...20).contains(digits.utf8.count) && digits.utf8.allSatisfy { (0x30...0x39).contains($0) }
    }

    /// Links do Apple Maps colados pela pessoa: nunca persistem `place` nem `subtitle` (coordenadas/endereços são resolvidos só em
    /// RAM ao renderizar o mapa, em conformidade com o Anexo 6 §§2.4–2.5). Num link com `place-id`, o `name` é do Mapas e também não
    /// é guardado; só vale o título que veio à parte, sem nome no próprio link.
    private static func maps(_ url: URL, query: [String: String], title: String?) -> AppLinkDraft {
        let label = clipped(query["name"], to: maximumTitleLength) ?? clipped(query["q"], to: maximumTitleLength)
        let userTitle = label ?? title
        if let placeID = AppLinkMap.sanitizedPlaceID(query["place-id"]) {
            let canonical = AppLinkSnapshot.canonicalPlaceURL(placeID: placeID) ?? url
            let authored = label == nil ? title : nil
            return AppLinkDraft(
                app: .maps, url: canonical, title: authored ?? AppLinkApp.maps.displayName,
                map: AppLinkMap(origin: .applePlaceID, placeID: placeID), titleSetByUser: authored != nil)
        }
        return AppLinkDraft(
            app: .maps, url: url, title: userTitle ?? AppLinkApp.maps.displayName,
            map: AppLinkMap(origin: .userProvided), titleSetByUser: userTitle != nil)
    }

    /// Link do Livros (`/br/book/<nome>/id<número>`): o número da loja sai do próprio endereço; autor e capa só vêm de uma busca,
    /// feita depois por quem cria o cartão.
    private static func books(_ url: URL, path: String, title: String?) -> AppLinkDraft {
        let last = path.split(separator: "/").last.map(String.init) ?? ""
        let storeID = last.hasPrefix("id") ? AppLinkBook.sanitizedStoreID(String(last.dropFirst(2))) : nil
        return AppLinkDraft(
            app: .books, url: url, title: title ?? AppLinkApp.books.displayName,
            book: storeID.map { AppLinkBook(storeID: $0) })
    }

    /// Referência bibliográfica da Open Library (`/works/OL…W` ou `/books/OL…M`): só a obra ou edição vira cartão de livro;
    /// outras páginas do site seguem como links comuns da web.
    private static func openLibraryBook(_ url: URL, title: String?) -> AppLinkDraft? {
        guard isOpenLibraryBookURL(url) else { return nil }
        return AppLinkDraft(app: .books, url: url, title: title ?? openLibraryTitle(in: url) ?? AppLinkApp.books.displayName)
    }

    /// Livro da Open Library sem título no endereço: como cartão de livro ele se chamaria só "Livros"; quem não tem o título ao lado cria um
    /// link comum, que busca o da página.
    public static func isUntitledOpenLibraryBook(_ url: URL) -> Bool {
        isOpenLibraryBookURL(url) && openLibraryTitle(in: url) == nil
    }

    /// O título que a Open Library põe no fim do endereço (`/works/OL1003040W/Dom_Casmurro`).
    static func openLibraryTitle(in url: URL) -> String? {
        let segments = url.path(percentEncoded: false).split(separator: "/")
        guard segments.count == 3 else { return nil }
        return clipped(String(segments[2]).replacing("_", with: " "), to: maximumTitleLength)
    }

    private static func weather(_ url: URL, query: [String: String], title: String?) -> AppLinkDraft {
        let city = clipped(query["city"], to: maximumTitleLength) ?? clipped(query["name"], to: maximumTitleLength)
        let latitude = query["lat"] ?? query["latitude"]
        let longitude = query["lng"] ?? query["longitude"]
        let place = latitude.flatMap { lat in longitude.flatMap { coordinates("\(lat),\($0)") } }.map {
            PlaceInfo(latitude: $0.latitude, longitude: $0.longitude, name: city)
        }
        return AppLinkDraft(app: .weather, url: url, title: city ?? title ?? AppLinkApp.weather.displayName, place: place)
    }

    // MARK: Leitura

    /// Os parâmetros já decodificados, com o nome em minúsculas; de um nome repetido vale o primeiro.
    private static func queryValues(of components: URLComponents) -> [String: String] {
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] {
            guard let value = item.value, values[item.name.lowercased()] == nil else { continue }
            values[item.name.lowercased()] = value
        }
        return values
    }

    /// "lat,lon" com números finitos dentro da faixa da Terra.
    private static func coordinates(_ text: String?) -> (latitude: Double, longitude: Double)? {
        guard let parts = text?.split(separator: ",", omittingEmptySubsequences: false), parts.count == 2,
            let latitude = Double(parts[0].trimmingCharacters(in: .whitespaces)),
            let longitude = Double(parts[1].trimmingCharacters(in: .whitespaces)),
            PlaceInfo(latitude: latitude, longitude: longitude).hasValidCoordinates
        else { return nil }
        return (latitude, longitude)
    }

    /// Sem espaços nas pontas, `nil` quando fica vazio e cortado em `limit` caracteres, com "…" no fim do corte.
    static func clipped(_ text: String?, to limit: Int) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed.count <= limit ? trimmed : String(trimmed.prefix(limit - 1)) + "…"
    }
}
