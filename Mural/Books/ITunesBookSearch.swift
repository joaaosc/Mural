import Foundation

/// A busca de livros na loja da Apple (iTunes Search API): um GET a `itunes.apple.com/search`, `https` e host fixos, resposta
/// de até 1 MiB, sessão efêmera (sem cookies, credenciais nem cache em disco) e prazo de 10 s. Sem chave, afiliado ou rastreio.
nonisolated struct ITunesBookSearch: BookSearchProviding {
    static let byteLimit = 1_024 * 1_024
    static let resultLimit = 25
    static let timeout: TimeInterval = 10
    /// A consulta mais longa enviada: o resto é cortado, para o endereço não crescer sem teto.
    static let maximumTermLength = 120

    /// País da loja (dois caracteres); `nil` ou outra coisa vira `us`. O padrão é a região do sistema.
    var region: String? = Locale.current.region?.identifier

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

    /// O endereço do pedido, montado com `URLComponents`; `nil` se a consulta for vazia.
    static func url(term: String, region: String?) -> URL? {
        let term = String(term.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maximumTermLength))
        guard !term.isEmpty, let value = term.addingPercentEncoding(withAllowedCharacters: unreserved) else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "itunes.apple.com"
        components.path = "/search"
        // Já em porcentagem: o `URLComponents` deixaria `+` e `&` literais no valor.
        components.percentEncodedQueryItems = [
            URLQueryItem(name: "media", value: "ebook"),
            URLQueryItem(name: "entity", value: "ebook"),
            URLQueryItem(name: "limit", value: String(resultLimit)),
            URLQueryItem(name: "country", value: country(for: region)),
            URLQueryItem(name: "term", value: value),
        ]
        return components.url
    }

    /// A região do sistema (`BR`, `PT`) em minúsculas; qualquer outra forma (`419`, vazio) cai em `us`.
    static func country(for region: String?) -> String {
        let code = region?.lowercased() ?? ""
        return code.count == 2 && code.allSatisfy({ $0.isASCII && $0.isLetter }) ? code : "us"
    }

    func search(_ term: String) async throws -> [BookSearchResult] {
        guard let url = Self.url(term: term, region: region) else { return [] }
        var request = URLRequest(url: url)
        request.timeoutInterval = Self.timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data: Data
        do {
            data = try await BoundedDownload.load(request, using: Self.session) { response in
                switch response.statusCode {
                case 200..<300: return BoundedDownload.Plan(maximumBytes: ITunesBookSearch.byteLimit, failsAboveMaximum: true)
                case 403, 429: throw BookSearchError.rateLimited
                default: throw BookSearchError.unreadable
                }
            }.data
        } catch let error as BookSearchError {
            throw error
        } catch let error as URLError {
            throw error.code == .dataLengthExceedsMaximum ? BookSearchError.unreadable : BookSearchError.offline
        }
        return try await Self.decode(data)
    }

    /// Fora do ator principal: ler até 1 MiB de JSON não trava a interface.
    @concurrent private nonisolated static func decode(_ data: Data) async throws -> [BookSearchResult] {
        try BookSearchDecoder.decode(data)
    }
}
