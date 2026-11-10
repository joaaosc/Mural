import Foundation

/// Sumário de um EPUB como lista achatada: o `nav` (`epub:type="toc"`) do EPUB 3 e, se ele não der entradas, o
/// `toc.ncx` do EPUB 2.
///
/// O sumário é um enfeite de navegação, então qualquer defeito nele (arquivo ausente, XML inválido, link que sai da raiz)
/// só encurta ou esvazia a lista; nunca impede de abrir o livro. Entradas com endereço remoto ou inseguro são puladas.
public struct EpubOutline: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public let title: String
        /// Capítulo no zip (mesma forma de `EpubPackage.ManifestItem.path`).
        public let path: String
        /// Âncora dentro do capítulo, sem o `#`.
        public let fragment: String?
        /// 0 = nível mais alto.
        public let level: Int
    }

    public static let maxLevels = 8
    public static let maxEntries = 2_000

    public let entries: [Entry]

    public init(package: EpubPackage, archive: ZipArchive) {
        var entries: [Entry] = []
        if let nav = package.navigationItem, let tree = try? XMLParsing.readTree(nav.path, in: archive) {
            entries = Self.navEntries(tree, itemPath: nav.path)
        }
        if entries.isEmpty, let ncx = package.ncxItem, archive.entry(named: ncx.path) != nil,
            let tree = try? XMLParsing.readTree(ncx.path, in: archive)
        {
            entries = Self.ncxEntries(tree, itemPath: ncx.path)
        }
        self.entries = entries
    }

    // MARK: EPUB 3

    private static func navEntries(_ root: XMLTreeNode, itemPath: String) -> [Entry] {
        let tocNav = root.descendants(named: "nav").first {
            ($0.attribute("type") ?? "").split(whereSeparator: \.isWhitespace).contains("toc")
        }
        guard let list = tocNav?.descendants(named: "ol").first else { return [] }
        var entries: [Entry] = []
        walkList(list, level: 0, itemPath: itemPath, into: &entries)
        return entries
    }

    /// `ol > li > (a | span) [+ ol]`. A recursão é limitada por `maxLevels` (e pela profundidade da árvore).
    private static func walkList(_ list: XMLTreeNode, level: Int, itemPath: String, into entries: inout [Entry]) {
        guard level < maxLevels else { return }
        for item in list.children(named: "li") {
            guard entries.count < maxEntries else { return }
            // `span` é só um rótulo de seção sem link: não vira entrada, mas as filhas continuam no nível seguinte.
            if let link = item.child(named: "a"), let href = link.attribute("href"),
                let entry = makeEntry(title: link.normalizedText, href: href, level: level, itemPath: itemPath)
            {
                entries.append(entry)
            }
            for sublist in item.children(named: "ol") { walkList(sublist, level: level + 1, itemPath: itemPath, into: &entries) }
        }
    }

    // MARK: EPUB 2

    private static func ncxEntries(_ root: XMLTreeNode, itemPath: String) -> [Entry] {
        guard let map = root.child(named: "navMap") else { return [] }
        var entries: [Entry] = []
        walkPoints(map, level: 0, itemPath: itemPath, into: &entries)
        return entries
    }

    /// `navMap > navPoint > (navLabel/text, content@src, navPoint…)`.
    private static func walkPoints(_ parent: XMLTreeNode, level: Int, itemPath: String, into entries: inout [Entry]) {
        guard level < maxLevels else { return }
        for point in parent.children(named: "navPoint") {
            guard entries.count < maxEntries else { return }
            let title = point.child(named: "navLabel")?.normalizedText ?? ""
            if let src = point.child(named: "content")?.attribute("src"),
                let entry = makeEntry(title: title, href: src, level: level, itemPath: itemPath)
            {
                entries.append(entry)
            }
            walkPoints(point, level: level + 1, itemPath: itemPath, into: &entries)
        }
    }

    /// Resolve o endereço contra a pasta do documento do sumário. `#ancora` sozinho aponta para o próprio documento.
    private static func makeEntry(title: String, href: String, level: Int, itemPath: String) -> Entry? {
        guard !EpubPath.isRemote(href) else { return nil }
        if href.hasPrefix("#") {
            let anchor = String(href.dropFirst())
            let fragment = anchor.isEmpty ? nil : anchor.removingPercentEncoding ?? anchor
            return Entry(title: title, path: itemPath, fragment: fragment, level: level)
        }
        guard let resolved = try? EpubPath.resolve(href, relativeTo: EpubPath.directory(of: itemPath)) else { return nil }
        return Entry(
            title: title, path: resolved.path, fragment: resolved.fragment.flatMap { $0.isEmpty ? nil : $0 }, level: level)
    }
}
