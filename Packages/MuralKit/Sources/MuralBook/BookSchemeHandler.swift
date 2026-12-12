import Foundation

/// O servidor dos arquivos de UM livro aberto no leitor, sem WebKit: recebe o método e o endereço pedidos e devolve a resposta.
///
/// O livro vem de fora (fronteira de confiança), então o servidor só entrega o que o próprio livro declara: o caminho pedido é
/// resolvido contra a raiz do zip (com `%XX`, `.`, `..` e barras normalizados ANTES da conferência), precisa estar no manifesto
/// do OPF e ter um tipo da lista fechada `servedMediaTypes`. O tipo servido é o do manifesto, nunca adivinhado pela extensão ou
/// pelo conteúdo. Tudo o mais (outro livro, outro método, entrada acima do teto) é 404 sem corpo. Toda resposta, inclusive a
/// recusa, leva a política de conteúdo que proíbe script, rede e objetos de fora.
public struct BookSchemeHandler: Sendable {
    /// Esquema próprio do leitor; o host é o do livro aberto (um por livro).
    public static let scheme = "mural-book"

    /// Nada de script, de rede, de `object`/`frame`: só imagens, estilos e fontes do próprio livro (e imagens em `data:`).
    public static let contentSecurityPolicy =
        "default-src 'none'; base-uri 'self'; form-action 'none'; img-src mural-book: data:; style-src mural-book: 'unsafe-inline'; font-src mural-book:"

    /// Teto de um capítulo (XHTML ou SVG carregado como documento), bem abaixo do de uma entrada qualquer: o capítulo inteiro vira
    /// DOM e colunas CSS na memória do WebKit. 8 MiB cobrem os maiores livros de um arquivo só (a Bíblia inteira em texto tem
    /// ~5 MiB); acima disso o capítulo é recusado e o leitor mostra o aviso de livro ilegível.
    public static let maxChapterSize = 8 * 1024 * 1024

    /// Tipos carregados como documento da página (os capítulos), sujeitos a `maxChapterSize`.
    private static let documentMediaTypes: Set<String> = ["application/xhtml+xml", "image/svg+xml"]

    /// Os tipos que o leitor serve: páginas XHTML, folhas de estilo, imagens e fontes (com os nomes antigos que os EPUB 2 usam).
    public static let servedMediaTypes: Set<String> = [
        "application/xhtml+xml", "text/css",
        "image/jpeg", "image/png", "image/gif", "image/webp", "image/svg+xml",
        "font/otf", "font/ttf", "font/woff", "font/woff2", "font/sfnt", "application/font-sfnt", "application/font-woff",
        "application/vnd.ms-opentype", "application/x-font-ttf", "application/x-font-otf", "application/x-font-truetype",
        "application/x-font-opentype",
    ]

    public struct Response: Equatable, Sendable {
        public let statusCode: Int
        public let headers: [String: String]
        public let body: Data

        public var contentType: String? { headers["Content-Type"] }

        static let notFound = Response(statusCode: 404, headers: BookSchemeHandler.headers(contentType: nil), body: Data())
    }

    /// Host do livro aberto, em minúsculas (o WebKit também baixa a caixa do host).
    public let host: String
    private let archive: ZipArchive
    /// Caminho no zip → tipo servido: só os itens do manifesto com tipo da lista.
    private let mediaTypes: [String: String]
    private let maxResourceSize: Int
    private let maxChapterSize: Int

    /// - Parameters:
    ///   - maxResourceSize: teto de uma resposta; o padrão é o teto de uma entrada do zip.
    ///   - maxChapterSize: teto de um documento (capítulo); vale também o `maxResourceSize`, se menor.
    public init(
        host: String, archive: ZipArchive, package: EpubPackage, maxResourceSize: Int = ZipArchive.Limits.maxEntrySize,
        maxChapterSize: Int = BookSchemeHandler.maxChapterSize
    ) {
        self.host = host.lowercased()
        self.archive = archive
        self.maxResourceSize = maxResourceSize
        self.maxChapterSize = min(maxChapterSize, maxResourceSize)
        var types: [String: String] = [:]
        for item in package.manifest {
            let type = Self.normalizedMediaType(item.mediaType)
            if Self.servedMediaTypes.contains(type), types[item.path] == nil { types[item.path] = type }
        }
        self.mediaTypes = types
    }

    /// Endereço de um arquivo do livro (`path` relativo à raiz do zip, como `ManifestItem.path`).
    public func url(for path: String) -> URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = host
        // O `path` do `URLComponents` codifica o que precisa (espaço, acentos) sozinho.
        components.path = "/" + path
        return components.url
    }

    /// Caminho no zip que o endereço pede, já normalizado; `nil` se o endereço não é deste livro ou sai da raiz.
    public func entryPath(of url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == Self.scheme, components.host?.lowercased() == host,
            components.user == nil, components.password == nil, components.port == nil
        else { return nil }
        // O caminho ainda codificado: a decodificação acontece uma vez só, em `EpubPath.resolve`, antes da conferência do `..`.
        var raw = components.percentEncodedPath
        guard raw.hasPrefix("/") else { return nil }
        raw.removeFirst()
        return try? EpubPath.resolve(raw, relativeTo: "").path
    }

    /// A resposta a um pedido. Só `GET`.
    public func respond(method: String?, url: URL?) -> Response {
        guard method == "GET", let url, let path = entryPath(of: url), let type = mediaTypes[path],
            let entry = archive.entry(named: path), entry.size <= sizeLimit(for: type),
            let data = try? archive.data(for: entry)
        else { return .notFound }
        return Response(statusCode: 200, headers: Self.headers(contentType: type), body: data)
    }

    /// `true` se o arquivo será entregue como documento (no manifesto, tipo da lista e dentro do teto). O leitor confere ANTES de
    /// carregar um capítulo: o WebKit mostra a recusa (404 sem corpo) como página em branco, sem erro nenhum.
    public func canServeDocument(at path: String) -> Bool {
        guard let type = mediaTypes[path], Self.documentMediaTypes.contains(type), let entry = archive.entry(named: path) else {
            return false
        }
        return entry.size <= sizeLimit(for: type)
    }

    private func sizeLimit(for type: String) -> Int {
        Self.documentMediaTypes.contains(type) ? maxChapterSize : maxResourceSize
    }

    // MARK: Contas

    /// `"Application/XHTML+XML; charset=utf-8"` → `"application/xhtml+xml"`.
    static func normalizedMediaType(_ value: String) -> String {
        let bare = value.split(separator: ";", maxSplits: 1).first.map(String.init) ?? ""
        return bare.trimmingCharacters(in: .whitespaces).lowercased()
    }

    static func headers(contentType: String?) -> [String: String] {
        var headers = [
            "Content-Security-Policy": contentSecurityPolicy,
            // O navegador não troca o tipo declarado por um que ele deduza do conteúdo.
            "X-Content-Type-Options": "nosniff",
            "Cache-Control": "no-store",
        ]
        headers["Content-Type"] = contentType
        return headers
    }
}
