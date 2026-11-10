import Foundation

/// Metadados e estrutura de um EPUB, lidos de `META-INF/container.xml` e do OPF. Só lê; não extrai capítulos.
///
/// Todos os caminhos (`ManifestItem.path`) são relativos à raiz do zip, já resolvidos contra a pasta do OPF, sem `%XX`
/// e sem `..`: servem direto como nome de entrada em `ZipArchive`. Um caminho que saia da raiz recusa o livro inteiro.
public struct EpubPackage: Sendable {
    public struct ManifestItem: Equatable, Sendable {
        public let id: String
        public let path: String
        public let mediaType: String
        public let properties: Set<String>
    }

    public struct SpineEntry: Equatable, Sendable {
        public let item: ManifestItem
        /// `false` para `linear="no"` (notas, folhas auxiliares): fora da leitura sequencial.
        public let isLinear: Bool
    }

    /// Caminho do OPF no zip.
    public let packagePath: String
    public let title: String?
    public let authors: [String]
    public let language: String?
    public let manifest: [ManifestItem]
    public let spineEntries: [SpineEntry]
    public let coverImage: ManifestItem?
    /// `rendition:layout` = `pre-paginated`.
    public let isFixedLayout: Bool
    /// Tem DRM: `rights.xml`, `sinf.xml` ou `encryption.xml` com algoritmo que não seja ofuscação de fonte.
    public let isProtected: Bool
    /// Documento de navegação do EPUB 3 (propriedade `nav`).
    public let navigationItem: ManifestItem?
    /// `toc.ncx` do EPUB 2.
    public let ncxItem: ManifestItem?

    /// Ordem dos capítulos. Por padrão só os lineares, que é o que um leitor sequencial e a busca querem.
    public func spine(includingNonLinear: Bool = false) -> [ManifestItem] {
        spineEntries.filter { includingNonLinear || $0.isLinear }.map(\.item)
    }

    public func item(id: String) -> ManifestItem? { manifest.first { $0.id == id } }

    public init(url: URL) throws {
        try self.init(archive: ZipArchive(url: url))
    }

    public init(archive: ZipArchive) throws {
        guard archive.entry(named: Self.containerPath) != nil else { throw EpubError.missingContainer }
        let container = try XMLParsing.readTree(Self.containerPath, in: archive)
        let rootfiles = container.descendants(named: "rootfile")
        let rootfile = rootfiles.first { $0.attribute("media-type") == "application/oebps-package+xml" } ?? rootfiles.first
        guard let href = rootfile?.attribute("full-path") else { throw EpubError.missingRootfile }
        // O `full-path` já é relativo à raiz do zip, sem pasta-base.
        let packagePath = try EpubPath.resolve(href, relativeTo: "").path
        guard archive.entry(named: packagePath) != nil else { throw EpubError.missingPackageDocument(packagePath) }

        let root = try XMLParsing.readTree(packagePath, in: archive)
        let baseDirectory = EpubPath.directory(of: packagePath)
        let metadata = root.child(named: "metadata")

        let manifest = try Self.readManifest(root.child(named: "manifest"), baseDirectory: baseDirectory)
        var itemsByID: [String: ManifestItem] = [:]
        for item in manifest where itemsByID[item.id] == nil { itemsByID[item.id] = item }

        var spineEntries: [SpineEntry] = []
        let spineNode = root.child(named: "spine")
        for itemref in spineNode?.children(named: "itemref") ?? [] {
            // Uma referência para id inexistente é lixo do autor do livro: some, sem derrubar o resto.
            guard let item = itemref.attribute("idref").flatMap({ itemsByID[$0] }) else { continue }
            spineEntries.append(SpineEntry(item: item, isLinear: itemref.attribute("linear")?.lowercased() != "no"))
        }

        let metas = metadata?.children(named: "meta") ?? []
        // EPUB 3 marca a capa no próprio item; o EPUB 2 usa `<meta name="cover" content="id-do-item">`.
        let coverMetaID = metas.first { $0.attribute("name") == "cover" }?.attribute("content")
        self.coverImage = manifest.first { $0.properties.contains("cover-image") } ?? coverMetaID.flatMap { itemsByID[$0] }

        self.packagePath = packagePath
        self.title = metadata?.children(named: "title").lazy.map(\.normalizedText).first { !$0.isEmpty }
        self.authors = (metadata?.children(named: "creator") ?? []).map(\.normalizedText).filter { !$0.isEmpty }
        self.language = metadata?.children(named: "language").lazy.map(\.normalizedText).first { !$0.isEmpty }
        self.manifest = manifest
        self.spineEntries = spineEntries
        // `refines` indica que a propriedade vale só para outro item; o layout do livro todo não tem esse atributo.
        self.isFixedLayout = metas.contains {
            $0.attribute("refines") == nil && $0.attribute("property") == "rendition:layout" && $0.normalizedText == "pre-paginated"
        }
        self.isProtected = Self.detectProtection(in: archive)
        self.navigationItem = manifest.first { $0.properties.contains("nav") }
        let ncxID = spineNode?.attribute("toc")
        self.ncxItem = ncxID.flatMap { itemsByID[$0] } ?? manifest.first { $0.mediaType == "application/x-dtbncx+xml" }
    }

    // MARK: Leitura

    private static let containerPath = "META-INF/container.xml"

    private static func readManifest(_ node: XMLTreeNode?, baseDirectory: String) throws -> [ManifestItem] {
        var items: [ManifestItem] = []
        for element in node?.children(named: "item") ?? [] {
            guard let id = element.attribute("id"), let href = element.attribute("href"), !EpubPath.isRemote(href) else { continue }
            let properties = (element.attribute("properties") ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
            items.append(
                ManifestItem(
                    id: id, path: try EpubPath.resolve(href, relativeTo: baseDirectory).path,
                    mediaType: element.attribute("media-type") ?? "", properties: Set(properties)))
        }
        return items
    }

    /// Os dois algoritmos que só embaralham fontes (não impedem a leitura do texto).
    private static let fontObfuscationAlgorithms: Set<String> = [
        "http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC",
    ]

    private static func detectProtection(in archive: ZipArchive) -> Bool {
        if archive.entry(named: "META-INF/rights.xml") != nil || archive.entry(named: "META-INF/sinf.xml") != nil { return true }
        guard archive.entry(named: "META-INF/encryption.xml") != nil else { return false }
        // Ilegível = não dá para provar que é só ofuscação de fonte; na dúvida, protegido.
        guard let tree = try? XMLParsing.readTree("META-INF/encryption.xml", in: archive) else { return true }
        func isFontObfuscation(_ method: XMLTreeNode) -> Bool {
            guard let algorithm = method.attribute("Algorithm") else { return false }
            // O atributo vem como escrito no arquivo: espaços nas pontas não mudam o algoritmo.
            return fontObfuscationAlgorithms.contains(algorithm.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        // Só é livre se TODO conteúdo listado declara método e todos os métodos são de fonte. Um `EncryptedData` sem
        // `EncryptionMethod` (ou um `CipherReference` fora de qualquer `EncryptedData`) não prova nada: protegido.
        let encrypted = tree.descendants(named: "EncryptedData")
        let wrappedReferences = encrypted.reduce(0) { $0 + $1.descendants(named: "CipherReference").count }
        if tree.descendants(named: "CipherReference").count > wrappedReferences { return true }
        if encrypted.contains(where: { $0.descendants(named: "EncryptionMethod").isEmpty }) { return true }
        return !tree.descendants(named: "EncryptionMethod").allSatisfy(isFontObfuscation)
    }
}

/// Caminhos de dentro do EPUB: resolução contra uma pasta-base, `%XX` e recusa do que sai da raiz.
enum EpubPath {
    /// Pasta de um caminho, com a barra final (`"OEBPS/content.opf"` → `"OEBPS/"`, `"a.opf"` → `""`).
    static func directory(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[...slash])
    }

    /// `true` para endereços com esquema (`http:`, `data:`, `mailto:`), que não apontam para dentro do zip.
    static func isRemote(_ href: String) -> Bool {
        guard let colon = href.firstIndex(of: ":") else { return false }
        let scheme = href[..<colon]
        guard let first = scheme.first, first.isLetter, first.isASCII else { return false }
        return scheme.allSatisfy { ($0.isLetter && $0.isASCII) || $0.isNumber || "+-.".contains($0) }
    }

    /// Resolve `href` (com `%XX`, fragmento e `..`) contra `baseDirectory` e devolve o caminho na raiz do zip e o fragmento.
    /// O `%XX` é decodificado ANTES da checagem, para `%2e%2e` não passar por `..`. Sair da raiz, caminho absoluto, barra
    /// invertida ou caminho vazio lançam `unsafePath`.
    static func resolve(_ href: String, relativeTo baseDirectory: String) throws -> (path: String, fragment: String?) {
        let pieces = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let rawPath = String(pieces.first ?? "")
        let fragment = pieces.count > 1 ? (String(pieces[1]).removingPercentEncoding ?? String(pieces[1])) : nil
        guard let decoded = rawPath.removingPercentEncoding, !decoded.isEmpty, !decoded.hasPrefix("/"), !decoded.contains("\\"),
            !decoded.unicodeScalars.contains(where: { $0.value < 0x20 })
        else { throw EpubError.unsafePath(href) }

        var components = baseDirectory.split(separator: "/").map(String.init)
        for component in decoded.split(separator: "/", omittingEmptySubsequences: true) {
            switch component {
            case ".": continue
            case "..":
                guard !components.isEmpty else { throw EpubError.unsafePath(href) }
                components.removeLast()
            default: components.append(String(component))
            }
        }
        guard !components.isEmpty else { throw EpubError.unsafePath(href) }
        return (components.joined(separator: "/"), fragment)
    }
}
