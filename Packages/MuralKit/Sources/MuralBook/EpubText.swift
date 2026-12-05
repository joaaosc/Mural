import Foundation

/// Texto puro de um capítulo XHTML, para a busca: sem marcas, sem `head`/`script`/`style` e com os espaços normalizados
/// (qualquer sequência de espaços e quebras vira um espaço só; cada bloco, como `p` ou `li`, separa as palavras).
///
/// O XHTML é lido como XML. Se não for XML válido (entidade HTML como `&nbsp;` sem DTD, marca sem fechar), cai num modo
/// tolerante que só tira as marcas e decodifica as entidades mais comuns. Os dois modos obedecem aos mesmos tetos:
/// no máximo 2 MiB de texto e 4 MiB de marcação lida por capítulo (`isTruncated` avisa quando algo foi cortado).
public struct EpubText: Equatable, Sendable {
    public static let maxTextBytes = 2 * 1024 * 1024

    public let text: String
    public let isTruncated: Bool

    public init(xhtml: Data) {
        var markup = xhtml
        var truncated = false
        if markup.count > XMLParsing.maxBytes {
            markup = markup.prefix(XMLParsing.maxBytes)
            truncated = true
        }
        // Uma entrada cortada não é XML válido: vai direto ao modo tolerante, que aguenta marcação incompleta.
        var accumulator: TextAccumulator? = truncated ? nil : Self.strictText(markup)
        if accumulator == nil {
            var fallback = TextAccumulator()
            TolerantTextExtractor.extract(String(decoding: markup, as: UTF8.self), into: &fallback)
            accumulator = fallback
        }
        self.text = accumulator?.text ?? ""
        self.isTruncated = truncated || (accumulator?.isFull ?? false)
    }

    private init(text: String, isTruncated: Bool) {
        self.text = text
        self.isTruncated = isTruncated
    }

    /// Lê o capítulo do zip. Falha só se a entrada não existe ou o zip a recusa; XHTML defeituoso não é erro.
    /// Entrada cujo tamanho declarado passa do teto de marcação não é extraída (o zip deixaria chegar a 64 MiB na memória
    /// só para o resto ser descartado): volta sem texto e com `isTruncated`.
    public init(path: String, in archive: ZipArchive) throws {
        guard let entry = archive.entry(named: path) else { throw ZipError.entryNotFound(path) }
        guard entry.size <= XMLParsing.maxBytes else {
            self.init(text: "", isTruncated: true)
            return
        }
        self.init(xhtml: try archive.data(for: entry))
    }

    /// `nil` quando o XML é inválido ou declara entidades (em qualquer codificação): quem chama cai no modo tolerante.
    static func strictText(_ data: Data) -> TextAccumulator? {
        guard !XMLParsing.declaresEntities(data) else { return nil }
        let collector = TextCollector()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = collector
        let succeeded = parser.parse()
        // Parar por texto cheio é sucesso (o parser reclama de ter sido abortado); parar por XML inválido não é.
        return succeeded || collector.accumulator.isFull ? collector.accumulator : nil
    }
}

// MARK: - Normalização

/// Junta texto já normalizado e conta os bytes UTF-8 para respeitar o teto.
struct TextAccumulator {
    private(set) var text = ""
    private(set) var isFull = false
    private var byteCount = 0
    private var pendingSpace = false

    mutating func append(_ string: String) {
        for scalar in string.unicodeScalars {
            guard !isFull else { return }
            if scalar.properties.isWhitespace {
                pendingSpace = true
                continue
            }
            let separator = pendingSpace && !text.isEmpty ? 1 : 0
            let cost = separator + UTF8.width(scalar)
            guard byteCount + cost <= EpubText.maxTextBytes else {
                isFull = true
                return
            }
            if separator == 1 { text.append(" ") }
            pendingSpace = false
            text.unicodeScalars.append(scalar)
            byteCount += cost
        }
    }

    /// Fim ou início de um bloco: a próxima palavra não gruda na anterior.
    mutating func boundary() { pendingSpace = true }
}

/// Elementos que separam palavras. Os demais (`span`, `b`, `a`…) não: uma letra capitular em `<span>` não parte a palavra.
private let blockElements: Set<String> = [
    "p", "div", "br", "hr", "li", "ul", "ol", "dl", "dt", "dd", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "td", "th", "table",
    "blockquote", "section", "article", "aside", "header", "footer", "nav", "pre", "figure", "figcaption", "body", "html",
    "address", "caption", "main", "title",
]

/// Elementos cujo conteúdo não é texto de leitura.
private let skippedElements: Set<String> = ["head", "script", "style"]

private final class TextCollector: EntityRejectingDelegate {
    var accumulator = TextAccumulator()
    /// 0 fora de um elemento ignorado; dentro, conta a profundidade para saber quando o elemento ignorado fecha.
    private var skipDepth = 0

    func parser(
        _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let name = localName(elementName).lowercased()
        if skipDepth > 0 {
            skipDepth += 1
        } else if skippedElements.contains(name) {
            skipDepth = 1
        } else if blockElements.contains(name) {
            accumulator.boundary()
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        if skipDepth > 0 {
            skipDepth -= 1
        } else if blockElements.contains(localName(elementName).lowercased()) {
            accumulator.boundary()
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { add(string, in: parser) }

    func parser(_ parser: XMLParser, foundCDATA block: Data) { add(String(decoding: block, as: UTF8.self), in: parser) }

    private func add(_ string: String, in parser: XMLParser) {
        guard skipDepth == 0 else { return }
        accumulator.append(string)
        if accumulator.isFull { parser.abortParsing() }
    }
}

// MARK: - Modo tolerante

/// Tira as marcas de um XHTML/HTML que o `XMLParser` recusou. Não valida nada: percorre o texto, pula comentários,
/// instruções, `script`/`style` e decodifica as entidades mais comuns (as demais ficam como estão).
private enum TolerantTextExtractor {
    static func extract(_ source: String, into accumulator: inout TextAccumulator) {
        let scalars = Array(source.unicodeScalars)
        var index = 0
        var run = ""
        func flushRun() {
            accumulator.append(run)
            run = ""
        }

        while index < scalars.count, !accumulator.isFull {
            let scalar = scalars[index]
            if scalar == "<", startsMarkup(scalars, at: index) {
                flushRun()
                index = skipMarkup(scalars, at: index, into: &accumulator)
            } else if scalar == "&" {
                let (decoded, next) = decodeEntity(scalars, at: index)
                run.unicodeScalars.append(contentsOf: decoded)
                index = next
            } else {
                run.unicodeScalars.append(scalar)
                index += 1
            }
        }
        flushRun()
    }

    /// `<` só abre marcação se vem letra, `/`, `!` ou `?` em seguida; "a < b" é texto comum e não pode engolir o parágrafo.
    private static func startsMarkup(_ scalars: [Unicode.Scalar], at index: Int) -> Bool {
        guard index + 1 < scalars.count else { return false }
        let next = scalars[index + 1]
        return (next.isASCII && next.properties.isAlphabetic) || next == "/" || next == "!" || next == "?"
    }

    /// Trata o que começa em `<` e devolve onde continuar.
    private static func skipMarkup(_ scalars: [Unicode.Scalar], at start: Int, into accumulator: inout TextAccumulator) -> Int {
        if matches("<!--", in: scalars, at: start) { return find("-->", in: scalars, from: start + 4).map { $0 + 3 } ?? scalars.count }
        if matches("<![CDATA[", in: scalars, at: start) {
            let contentStart = start + 9
            let contentEnd = find("]]>", in: scalars, from: contentStart) ?? scalars.count
            var content = ""
            content.unicodeScalars.append(contentsOf: scalars[contentStart..<contentEnd])
            accumulator.append(content)
            return min(contentEnd + 3, scalars.count)
        }
        // Fim da marca, respeitando aspas (um `>` dentro de um atributo não fecha a marca).
        var end = start + 1
        var quote: Unicode.Scalar?
        while end < scalars.count {
            let current = scalars[end]
            if let open = quote {
                if current == open { quote = nil }
            } else if current == "\"" || current == "'" {
                quote = current
            } else if current == ">" {
                break
            }
            end += 1
        }
        let after = min(end + 1, scalars.count)
        let selfClosing = end < scalars.count && scalars[end - 1] == "/"

        var nameIndex = start + 1
        let closing = nameIndex < scalars.count && scalars[nameIndex] == "/"
        if closing { nameIndex += 1 }
        var name = ""
        while nameIndex < end, isNameScalar(scalars[nameIndex]) {
            name.unicodeScalars.append(scalars[nameIndex])
            nameIndex += 1
        }
        name = localName(name).lowercased()

        if !closing, !selfClosing, name == "script" || name == "style" {
            // Pula até o fechamento; sem fechamento, o resto do arquivo é código e some.
            return find("</\(name)", in: scalars, from: after).flatMap { close in
                scalars[close...].firstIndex(of: ">").map { $0 + 1 }
            } ?? scalars.count
        }
        if blockElements.contains(name) { accumulator.boundary() }
        return after
    }

    private static func matches(_ literal: String, in scalars: [Unicode.Scalar], at index: Int) -> Bool {
        var position = index
        for expected in literal.unicodeScalars {
            guard position < scalars.count, scalars[position] == expected else { return false }
            position += 1
        }
        return true
    }

    /// Procura `literal` (já em minúsculas) sem diferenciar maiúsculas de minúsculas ASCII.
    private static func find(_ literal: String, in scalars: [Unicode.Scalar], from start: Int) -> Int? {
        let expected = Array(literal.unicodeScalars)
        guard !expected.isEmpty, start >= 0, scalars.count >= expected.count else { return nil }
        var index = start
        while index + expected.count <= scalars.count {
            if (0..<expected.count).allSatisfy({ lowercased(scalars[index + $0]) == expected[$0] }) { return index }
            index += 1
        }
        return nil
    }

    private static func lowercased(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        scalar.value >= 0x41 && scalar.value <= 0x5A ? Unicode.Scalar(scalar.value + 0x20) ?? scalar : scalar
    }

    private static func isNameScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isAlphabetic || (scalar.value >= 0x30 && scalar.value <= 0x39) || scalar == ":" || scalar == "-"
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}", "mdash": "—", "ndash": "–",
        "hellip": "…", "laquo": "«", "raquo": "»", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "copy": "©",
        "shy": "",
    ]

    /// `&nome;`, `&#123;` ou `&#x1F;`. Sem `;` por perto, ou nome desconhecido, o `&` fica como texto.
    private static func decodeEntity(_ scalars: [Unicode.Scalar], at start: Int) -> (String.UnicodeScalarView, Int) {
        let limit = min(start + 12, scalars.count)
        guard let semicolon = scalars[start..<limit].firstIndex(of: ";") else { return ("&".unicodeScalars, start + 1) }
        var body = ""
        body.unicodeScalars.append(contentsOf: scalars[(start + 1)..<semicolon])
        var replacement: String?
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let value = digits.hasPrefix("x") || digits.hasPrefix("X") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            replacement = value.flatMap { Unicode.Scalar($0) }.map { String($0) }
        } else {
            replacement = namedEntities[body]
        }
        guard let replacement else { return ("&".unicodeScalars, start + 1) }
        return (replacement.unicodeScalars, semicolon + 1)
    }
}
