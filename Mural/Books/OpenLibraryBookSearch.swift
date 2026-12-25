import Foundation

/// Busca bibliográfica aberta pela Open Library Search API (metadados em domínio público CC0 — Rota B).
/// Faz um GET a `openlibrary.org/search.json`, `https` e host fixos, projeção enxuta de campos, resposta de até 1 MiB,
/// sessão efêmera (sem cookies, credenciais nem cache em disco), `User-Agent` identificando o aplicativo e prazo de 12 s.
/// Não baixa capas de terceiros: o cartão usa a capa de tecido própria do Buvard.
nonisolated struct OpenLibraryBookSearch: BookSearchProviding {
    static let byteLimit = 1_024 * 1_024
    static let resultLimit = 25
    static let timeout: TimeInterval = 12
    /// A consulta mais longa enviada: o resto é cortado, para o endereço não crescer sem teto.
    static let maximumTermLength = 120
    /// Identificação do aplicativo pedida pelas diretrizes de uso da Open Library.
    static let userAgent = "Buvard (https://buvard.pages.dev)"
    /// Campos mínimos pedidos à API para manter a resposta pequena (tipicamente 2–15 KiB) e localizar títulos por edição.
    static let requestedFields = "key,title,author_name,first_publish_year,subject,editions,editions.title,editions.language"

    var source: BookSearchSource { .openLibrary }

    /// Idioma preferido (ISO 639-1, duas letras); `nil` deixa o padrão da API. Por padrão segue o idioma atual do sistema.
    var language: String? = Locale.current.language.languageCode?.identifier

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    /// Só letras, dígitos e `-._~`: o resto (espaço, acento, `&`, `+`, `=`) vai em porcentagem, em UTF-8.
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// Código de idioma de duas letras ASCII em minúsculas; qualquer outro valor vira `nil`.
    static func languageCode(for identifier: String?) -> String? {
        let code = identifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        return code.count == 2 && code.allSatisfy({ $0.isASCII && $0.isLetter }) ? code : nil
    }

    /// O endereço do pedido, montado com `URLComponents`; `nil` se a consulta for vazia.
    static func url(term: String, language: String?) -> URL? {
        let term = String(term.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumTermLength))
        guard !term.isEmpty, let encodedTerm = term.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "openlibrary.org"
        components.path = "/search.json"
        var items = [
            URLQueryItem(name: "q", value: encodedTerm),
            URLQueryItem(name: "limit", value: String(resultLimit)),
            URLQueryItem(name: "fields", value: requestedFields),
        ]
        if let code = languageCode(for: language) {
            items.append(URLQueryItem(name: "lang", value: code))
        }
        components.percentEncodedQueryItems = items
        return components.url
    }

    func search(_ term: String) async throws -> [BookSearchResult] {
        let preferredLanguage = Self.languageCode(for: language)
        guard let url = Self.url(term: term, language: preferredLanguage) else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = Self.timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        let data: Data
        do {
            data = try await BoundedDownload.load(request, using: Self.session) { response in
                switch response.statusCode {
                case 200..<300: return BoundedDownload.Plan(maximumBytes: OpenLibraryBookSearch.byteLimit, failsAboveMaximum: true)
                case 403, 429: throw BookSearchError.rateLimited
                default: throw BookSearchError.unreadable
                }
            }.data
        } catch let error as BookSearchError {
            throw error
        } catch let error as URLError {
            throw error.code == .dataLengthExceedsMaximum ? BookSearchError.unreadable : BookSearchError.offline
        }
        return try await Self.decode(data, preferredLanguage: preferredLanguage)
    }

    /// Fora do ator principal: ler até 1 MiB de JSON não trava a interface.
    @concurrent private nonisolated static func decode(
        _ data: Data, preferredLanguage: String?
    ) async throws -> [BookSearchResult] {
        try OpenLibraryBookDecoder.decode(data, preferredLanguage: preferredLanguage)
    }
}
