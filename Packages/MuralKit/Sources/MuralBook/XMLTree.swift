import Foundation

/// Erros do leitor de EPUB (os do zip sobem como `ZipError`, sem embrulho).
public enum EpubError: Error, Equatable, Sendable {
    /// Falta `META-INF/container.xml`: não é um EPUB.
    case missingContainer
    /// O `container.xml` não indica nenhum pacote OPF.
    case missingRootfile
    /// O OPF indicado não existe no zip.
    case missingPackageDocument(String)
    /// Um XML que o leitor precisa não é XML válido (ou é fundo demais, ou declara entidades).
    case invalidXML(String)
    case xmlTooLarge(String)
    /// Um caminho do pacote sai da raiz do arquivo ou é absoluto.
    case unsafePath(String)
}

/// Nó de uma árvore mínima de elementos. Os nomes são locais (sem prefixo `dc:`/`epub:`), pois cada formato do EPUB usa
/// prefixos diferentes para os mesmos espaços de nomes.
final class XMLTreeNode {
    enum Segment {
        case text(String)
        case element(XMLTreeNode)
    }

    let name: String
    let attributes: [String: String]
    fileprivate(set) var segments: [Segment] = []

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    var children: [XMLTreeNode] {
        var nodes: [XMLTreeNode] = []
        for case .element(let node) in segments { nodes.append(node) }
        return nodes
    }

    func children(named name: String) -> [XMLTreeNode] { children.filter { $0.name == name } }
    func child(named name: String) -> XMLTreeNode? { children.first { $0.name == name } }

    /// Valor do atributo pelo nome local: `type` casa com `epub:type`, `src` casa com `src`.
    func attribute(_ local: String) -> String? {
        if let value = attributes[local] { return value }
        return attributes.first { $0.key.hasSuffix(":" + local) }?.value
    }

    /// Todos os descendentes com esse nome, em ordem de documento (sem recursão: a árvore já é limitada, mas assim não importa).
    func descendants(named name: String) -> [XMLTreeNode] {
        var found: [XMLTreeNode] = []
        var pending: [XMLTreeNode] = children.reversed()
        while let node = pending.popLast() {
            if node.name == name { found.append(node) }
            pending.append(contentsOf: node.children.reversed())
        }
        return found
    }

    /// Texto de todos os descendentes em ordem, com os espaços normalizados.
    var normalizedText: String {
        var parts: [String] = []
        var pending: [Segment] = segments.reversed()
        while let segment = pending.popLast() {
            switch segment {
            case .text(let text): parts.append(text)
            case .element(let node): pending.append(contentsOf: node.segments.reversed())
            }
        }
        return parts.joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

enum XMLParsing {
    /// Teto de bytes por arquivo XML: o `XMLParser` lê tudo na memória e o OPF/NCX/nav nunca chegam perto disso.
    static let maxBytes = 4 * 1024 * 1024
    /// Profundidade máxima da árvore (protege a recursão de quem percorre a árvore e a memória de `<a><a><a>…`).
    static let maxDepth = 256
    /// Elementos por arquivo: 4 MiB de `<a/>` seriam um milhão de objetos; um OPF ou sumário real tem uma fração disso.
    static let maxNodes = 200_000

    /// Lê o XML de `path` no zip, recusando antes de extrair se o tamanho declarado passa do teto.
    static func readTree(_ path: String, in archive: ZipArchive) throws -> XMLTreeNode {
        guard let entry = archive.entry(named: path) else { throw EpubError.invalidXML(path) }
        guard entry.size <= maxBytes else { throw EpubError.xmlTooLarge(path) }
        return try parse(try archive.data(for: entry), path: path)
    }

    /// `true` se os bytes contêm `<!ENTITY` em ASCII/UTF-8.
    static func declaresEntities(_ data: Data) -> Bool { data.range(of: Data("<!ENTITY".utf8)) != nil }

    static func parse(_ data: Data, path: String) throws -> XMLTreeNode {
        guard data.count <= maxBytes else { throw EpubError.xmlTooLarge(path) }
        // Entidades internas (`<!ENTITY>`) podem se multiplicar ("bilhão de risadas"); EPUB legítimo não precisa delas.
        // A busca nos bytes é só o atalho barato (não vê UTF-16); `EntityRejectingDelegate` barra o resto durante a leitura.
        guard !declaresEntities(data) else { throw EpubError.invalidXML(path) }

        let builder = TreeBuilder()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = builder
        let succeeded = parser.parse()
        guard succeeded, !builder.exceededLimits, let root = builder.root else { throw EpubError.invalidXML(path) }
        return root
    }
}

/// Nome local de um elemento: tira o prefixo (`dc:title` → `title`).
func localName(_ qualified: String) -> String {
    qualified.split(separator: ":").last.map(String.init) ?? qualified
}

/// Base dos delegados que leem XML de fora: aborta a leitura ao ver QUALQUER declaração de entidade (interna, externa ou
/// não analisada) ou um pedido para resolver entidade externa. Vale em qualquer codificação, ao contrário da busca por
/// `<!ENTITY` nos bytes, e o `parse()` devolve `false` quando a leitura é abortada.
class EntityRejectingDelegate: NSObject, XMLParserDelegate {
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) {
        parser.abortParsing()
    }

    func parser(
        _ parser: XMLParser, foundUnparsedEntityDeclarationWithName name: String, publicID: String?, systemID: String?,
        notationName: String?
    ) {
        parser.abortParsing()
    }

    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? {
        parser.abortParsing()
        return nil
    }
}

private final class TreeBuilder: EntityRejectingDelegate {
    var root: XMLTreeNode?
    var exceededLimits = false
    private var stack: [XMLTreeNode] = []
    private var nodeCount = 0

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        nodeCount += 1
        guard stack.count < XMLParsing.maxDepth, nodeCount <= XMLParsing.maxNodes else {
            exceededLimits = true
            parser.abortParsing()
            return
        }
        let node = XMLTreeNode(name: localName(elementName), attributes: attributeDict)
        if let parent = stack.last {
            parent.segments.append(.element(node))
        } else if root == nil {
            root = node
        }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        _ = stack.popLast()
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        stack.last?.segments.append(.text(string))
    }

    func parser(_ parser: XMLParser, foundCDATA block: Data) {
        stack.last?.segments.append(.text(String(decoding: block, as: UTF8.self)))
    }
}

/// Leitura em sequência de um XML de fora grande demais para virar árvore (a planilha de um `.xlsx`), com a mesma recusa a
/// entidades. Os nomes chegam sem o prefixo.
public enum XMLEvents {
    /// - Returns: `false` se o XML é inválido ou declara entidades; o que já foi entregue deve ser descartado.
    public static func read(
        _ data: Data, start: @escaping (_ name: String, _ attributes: [String: String]) -> Void,
        text: @escaping (String) -> Void, end: @escaping (_ name: String) -> Void
    ) -> Bool {
        let delegate = EventForwarder(start: start, text: text, end: end)
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        return parser.parse()
    }
}

private final class EventForwarder: EntityRejectingDelegate {
    private let start: (String, [String: String]) -> Void
    private let text: (String) -> Void
    private let end: (String) -> Void

    init(start: @escaping (String, [String: String]) -> Void, text: @escaping (String) -> Void, end: @escaping (String) -> Void) {
        self.start = start
        self.text = text
        self.end = end
    }

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        start(localName(elementName), attributeDict)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        end(localName(elementName))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text(string) }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { text(String(decoding: block, as: UTF8.self)) }
}
