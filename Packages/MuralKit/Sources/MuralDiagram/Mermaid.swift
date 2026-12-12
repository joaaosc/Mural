import Foundation

public enum Mermaid {
    static let maximumLineBytes = 4_096
    static let maximumTextBytes = 1_048_576
    /// O cabeçalho e uma linha por nó, ligação e estilo, nos tetos do diagrama. Uma declaração repetida não cria nada, então sem este
    /// teto 1 MB de `A[x]` passaria por todas as expressões linha a linha, na linha principal.
    static let maximumStatements = 1 + Diagram.Limits.maximumNodes + Diagram.Limits.maximumEdges + maximumStyles
    static let maximumStyles = 1_000

    // Compiladas uma vez: compilar a cada linha custava mais que casar.
    private static let quoteRegex = try! NSRegularExpression(pattern: #""([^"]*)""#)
    private static let headerRegex = try! NSRegularExpression(pattern: #"(?:flowchart|graph)\s+(TB|TD|BT|LR|RL)"#)
    private static let styleRegex = try! NSRegularExpression(pattern: #"style\s+([A-Za-z_][A-Za-z0-9_]*)\s+(.+)"#)
    private static let hexColorRegex = try! NSRegularExpression(pattern: #"#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})"#)
    private static let edgeRegex = try! NSRegularExpression(
        pattern:
            #"([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))?\s*(-->|---)\s*(?:\|([^|\[\]{}()]+)\|\s*)?([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))?"#
    )
    private static let nodeRegex = try! NSRegularExpression(
        pattern: #"([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))"#)
    private static let identifierRegex = try! NSRegularExpression(pattern: #"[A-Za-z_][A-Za-z0-9_]*"#)

    private static func match(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        guard let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            result.range == NSRange(text.startIndex..., in: text)
        else { return nil }
        return (0..<result.numberOfRanges).map { index in
            guard let range = Range(result.range(at: index), in: text) else { return "" }
            return String(text[range])
        }
    }

    public static func parse(_ text: String) throws -> Diagram {
        guard text.utf8.count <= maximumTextBytes else {
            throw MermaidError(
                line: 1, column: 1,
                message: String(
                    localized: "Texto Mermaid grande demais (limite de 1 MB)", bundle: #bundle,
                    comment:
                        "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                ))
        }
        // "\r\n" é um quebra só; sem isto o separador por `.newlines` o contaria duas vezes e os diagnósticos dobrariam a linha.
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
        var diagram: Diagram?
        var styles: [(Int, String, Diagram.Style)] = []
        var defined: [String: String] = [:]
        var statements = 0
        // A posição de cada nó por id (a leitura só acrescenta nós): procurar na lista a cada ligação era quadrático.
        var nodeIndex: [String: Int] = [:]
        func ensureNode(_ id: String, _ diagram: inout Diagram) -> Int {
            if let index = nodeIndex[id] { return index }
            diagram.nodes.append(.init(id: id, label: id))
            nodeIndex[id] = diagram.nodes.count - 1
            return diagram.nodes.count - 1
        }
        for (offset, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            let number = offset + 1
            // Antes de qualquer expressão regular: uma linha enorme não pode custar tempo desproporcional.
            guard raw.utf8.count <= maximumLineBytes else {
                throw MermaidError(
                    line: number, column: 1,
                    message: String(
                        localized: "Linha longa demais (limite de \(String(maximumLineBytes)) bytes)", bundle: #bundle,
                        comment:
                            "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»). O valor é o máximo de bytes por linha."
                    ))
            }
            statements += 1
            guard statements <= maximumStatements else {
                throw MermaidError(
                    line: number, column: 1,
                    message: String(
                        localized: "Linhas demais (limite de \(String(maximumStatements)) comandos)", bundle: #bundle,
                        comment:
                            "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»). O valor é o máximo de comandos."
                    ))
            }
            func fail(_ message: String, near fragment: String? = nil) -> MermaidError {
                var column = raw.prefix(while: { $0.isWhitespace }).count + 1
                if let fragment, let range = raw.range(of: fragment) {
                    column = raw.distance(from: raw.startIndex, to: range.lowerBound) + 1
                }
                return MermaidError(line: number, column: column, message: message)
            }
            guard !line.contains("\u{1}") else {
                throw fail(
                    String(
                        localized: "Caractere de controle não suportado", bundle: #bundle,
                        comment:
                            "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                    ))
            }
            // Textos entre aspas viram marcadores, para o resto da linha seguir as regras sem aspas; voltam ao valor ao atribuir.
            var quoted: [String] = []
            let flat = quoteRegex.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed().reduce(line) { text, hit in
                guard let whole = Range(hit.range, in: text), let inner = Range(hit.range(at: 1), in: text) else { return text }
                quoted.append(unescape(String(text[inner])))
                return text.replacingCharacters(in: whole, with: "\u{1}\(quoted.count - 1)\u{1}")
            }
            // Repetir a declaração com a mesma forma e o mesmo texto é aceito; com outro conteúdo, é conflito.
            func declare(_ id: String, _ shape: Diagram.Shape, _ label: String) throws {
                let signature = "\(shape.rawValue)\u{1}\(label)"
                if let previous = defined[id], previous != signature {
                    throw fail(
                        String(
                            localized: "Nó declarado mais de uma vez", bundle: #bundle,
                            comment:
                                "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»). «Nó» é uma caixa do diagrama."
                        ))
                }
                defined[id] = signature
            }
            func restore(_ label: String) -> String {
                var result = label
                for (index, value) in quoted.enumerated() { result = result.replacingOccurrences(of: "\u{1}\(index)\u{1}", with: value) }
                return result
            }
            if diagram == nil {
                guard let parts = match(headerRegex, line) else {
                    throw fail(
                        String(
                            localized: "Cabeçalho de flowchart inválido", bundle: #bundle,
                            comment:
                                "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                        ))
                }
                diagram = Diagram(direction: Diagram.Direction(rawValue: parts[1] == "TD" ? "TB" : parts[1])!)
                continue
            }
            guard var current = diagram else { continue }
            if let parts = match(styleRegex, flat) {
                var style = Diagram.Style()
                var seen = Set<String>()
                for property in parts[2].split(separator: ",", omittingEmptySubsequences: false) {
                    let pair = property.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                    guard pair.count == 2 else {
                        throw fail(
                            String(
                                localized: "Estilo inválido", bundle: #bundle,
                                comment:
                                    "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                            ))
                    }
                    let key = pair[0].trimmingCharacters(in: .whitespaces)
                    let value = pair[1].trimmingCharacters(in: .whitespaces)
                    guard seen.insert(key).inserted else {
                        throw fail(
                            String(
                                localized: "Propriedade de estilo repetida", bundle: #bundle,
                                comment:
                                    "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                            ), near: key)
                    }
                    // O desenho só entende #RRGGBB: #RGB é expandido aqui e nomes de cor são recusados com o lugar do erro.
                    guard let hex = match(hexColorRegex, value)?[1] else {
                        throw fail(
                            String(
                                localized: "Cor inválida: use #RGB ou #RRGGBB", bundle: #bundle,
                                comment:
                                    "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                            ), near: value)
                    }
                    let color = "#" + (hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex)
                    switch key {
                    case "fill": style.fill = color
                    case "stroke": style.stroke = color
                    case "color": style.color = color
                    default:
                        throw fail(
                            String(
                                localized: "Propriedade de estilo não suportada", bundle: #bundle,
                                comment:
                                    "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                            ), near: key)
                    }
                }
                styles.append((number, parts[1], style))
            } else if let parts = match(edgeRegex, flat) {
                for start in [1, 7] {
                    let id = parts[start]
                    let index = ensureNode(id, &current)
                    let labels = Array(parts[(start + 1)...(start + 3)])
                    if let shapeIndex = labels.firstIndex(where: { !$0.isEmpty }) {
                        let shape = [Diagram.Shape.rectangle, .diamond, .circle][shapeIndex]
                        let label = restore(labels[shapeIndex])
                        try declare(id, shape, label)
                        current.nodes[index].shape = shape
                        current.nodes[index].label = label
                    }
                }
                current.edges.append(
                    .init(source: parts[1], target: parts[7], label: parts[6].isEmpty ? nil : restore(parts[6]), arrow: parts[5] == "-->"))
            } else if let parts = match(nodeRegex, flat) {
                let shape: Diagram.Shape = !parts[2].isEmpty ? .rectangle : (!parts[3].isEmpty ? .diamond : .circle)
                let label = restore([parts[2], parts[3], parts[4]].first(where: { !$0.isEmpty })!)
                try declare(parts[1], shape, label)
                let index = ensureNode(parts[1], &current)
                current.nodes[index].shape = shape
                current.nodes[index].label = label
            } else {
                throw fail(
                    String(
                        localized: "Sintaxe não suportada", bundle: #bundle,
                        comment:
                            "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                    ))
            }
            guard current.nodes.count <= 1_000, current.edges.count <= 3_000, styles.count <= maximumStyles else {
                throw fail(
                    String(
                        localized: "Diagrama excede os limites suportados", bundle: #bundle,
                        comment:
                            "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                    ))
            }
            diagram = current
        }
        guard var result = diagram else {
            throw MermaidError(
                line: 1, column: 1,
                message: String(
                    localized: "Cabeçalho ausente", bundle: #bundle,
                    comment:
                        "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                ))
        }
        // Os textos uma vez, no fim: conferir todos a cada linha custava tempo quadrático no diagrama grande.
        guard result.nodes.allSatisfy({ $0.label.utf8.count <= 4_096 }),
            result.edges.allSatisfy({ ($0.label?.utf8.count ?? 0) <= 4_096 })
        else {
            throw MermaidError(
                line: 1, column: 1,
                message: String(
                    localized: "Diagrama excede os limites suportados", bundle: #bundle,
                    comment:
                        "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                ))
        }
        for (line, id, style) in styles {
            guard let index = nodeIndex[id] else {
                throw MermaidError(
                    line: line, column: 1,
                    message: String(
                        localized: "Estilo para nó inexistente", bundle: #bundle,
                        comment:
                            "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»). «Nó» é uma caixa do diagrama."
                    ))
            }
            // Várias linhas `style` do mesmo nó se somam; a última vence só no que repete.
            result.nodes[index].style.fill = style.fill ?? result.nodes[index].style.fill
            result.nodes[index].style.stroke = style.stroke ?? result.nodes[index].style.stroke
            result.nodes[index].style.color = style.color ?? result.nodes[index].style.color
        }
        layout(&result)
        return result
    }

    /// Texto entre aspas. Escapes simétricos (entidades numéricas do Mermaid): `#` vira `#35;`, `"` vira `#quot;` e TODOS os fins de
    /// linha que o `parse` separa (`CharacterSet.newlines`: U+000A a U+000D, U+0085, U+2028 e U+2029) viram `#10;` a `#8233;`,
    /// porque a sintaxe aceita um nó por linha. Entre aspas, `() [] {} |` e o texto vazio valem.
    private static func quote(_ text: String) -> String {
        let escaped =
            text
            .replacingOccurrences(of: "#", with: "#35;")
            .replacingOccurrences(of: "\"", with: "#quot;")
            .replacingOccurrences(of: "\n", with: "#10;")
            .replacingOccurrences(of: "\u{000B}", with: "#11;")
            .replacingOccurrences(of: "\u{000C}", with: "#12;")
            .replacingOccurrences(of: "\r", with: "#13;")
            .replacingOccurrences(of: "\u{0085}", with: "#133;")
            .replacingOccurrences(of: "\u{2028}", with: "#8232;")
            .replacingOccurrences(of: "\u{2029}", with: "#8233;")
        return "\"" + escaped + "\""
    }

    /// O inverso de `quote`, numa passagem só (`#35;quot;` volta a `#quot;`, e não a `"`).
    private static func unescape(_ text: String) -> String {
        guard text.contains("#") else { return text }
        let table = [
            "quot": "\"", "35": "#", "10": "\n", "11": "\u{000B}", "12": "\u{000C}", "13": "\r", "133": "\u{0085}",
            "8232": "\u{2028}", "8233": "\u{2029}",
        ]
        var result = ""
        var rest = Substring(text)
        while let hash = rest.firstIndex(of: "#") {
            result += rest[..<hash]
            let tail = rest[rest.index(after: hash)...]
            if let end = tail.firstIndex(of: ";"), let value = table[String(tail[..<end])] {
                result += value
                rest = tail[tail.index(after: end)...]
            } else {
                result += "#"
                rest = tail
            }
        }
        return result + rest
    }

    public static func export(_ diagram: Diagram) throws -> String {
        guard diagram.nodes.count <= 1_000, diagram.edges.count <= 3_000,
            diagram.nodes.allSatisfy({ node in
                node.label.utf8.count <= 4_096 && node.x.isFinite && node.y.isFinite && node.width.isFinite && node.width > 0
                    && node.height.isFinite && node.height > 0 && node.fontSize.isFinite && node.fontSize > 0
            }),
            diagram.edges.allSatisfy({ ($0.label?.utf8.count ?? 0) <= 4_096 })
        else {
            throw MermaidError(
                line: 1, column: 1,
                message: String(
                    localized: "Diagrama possui valores inválidos ou excede os limites", bundle: #bundle,
                    comment:
                        "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                ))
        }
        var lines = ["flowchart \(diagram.direction.rawValue)"]
        for node in diagram.nodes {
            guard match(identifierRegex, node.id) != nil else {
                throw MermaidError(
                    line: 1, column: 1,
                    message: String(
                        localized: "O identificador \"\(node.id)\" não é representável em Mermaid", bundle: #bundle,
                        comment:
                            "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»). O valor é o identificador de uma caixa do diagrama."
                    ))
            }
            let text = quote(node.label)
            let label: String
            switch node.shape {
            case .rectangle: label = "[\(text)]"
            case .diamond: label = "{\(text)}"
            case .circle: label = "((\(text)))"
            }
            lines.append("    \(node.id)\(label)")
        }
        for edge in diagram.edges {
            let label = edge.label.map { "|\(quote($0))|" } ?? ""
            lines.append("    \(edge.source) \(edge.arrow ? "-->" : "---")\(label) \(edge.target)")
        }
        for node in diagram.nodes {
            let values = [("fill", node.style.fill), ("stroke", node.style.stroke), ("color", node.style.color)]
                .compactMap { key, value in value.map { "\(key):\($0)" } }
            if !values.isEmpty { lines.append("    style \(node.id) \(values.joined(separator: ","))") }
        }
        let output = lines.joined(separator: "\n")
        let parsed = try parse(output)
        // Ler de volta tem de dar o mesmo diagrama (estrutura, textos e estilos); posições o `layout` refaz.
        guard parsed.direction == diagram.direction, parsed.edges == diagram.edges,
            parsed.nodes.count == diagram.nodes.count,
            zip(parsed.nodes, diagram.nodes).allSatisfy({
                $0.id == $1.id && $0.label == $1.label && $0.shape == $1.shape && $0.style == $1.style
            })
        else {
            throw MermaidError(
                line: 1, column: 1,
                message: String(
                    localized: "O diagrama não cabe na sintaxe Mermaid sem perder informação", bundle: #bundle,
                    comment:
                        "Erro de sintaxe ao ler um diagrama escrito em Mermaid (linguagem de texto para diagramas; não traduza «Mermaid» nem «flowchart»)."
                ))
        }
        return output
    }

    public static func layout(_ diagram: inout Diagram) {
        // Ordem estável também para ciclos: cada nó recebe a primeira profundidade alcançada.
        var depths: [String: Int] = [:]
        let targets = Set(diagram.edges.map(\.target))
        var queue = diagram.nodes.filter { !targets.contains($0.id) }.map { ($0.id, 0) }
        if queue.isEmpty, let first = diagram.nodes.first { queue.append((first.id, 0)) }
        var cursor = 0
        while cursor < queue.count {
            let (id, depth) = queue[cursor]
            cursor += 1
            guard depths[id] == nil else { continue }
            depths[id] = depth
            queue.append(contentsOf: diagram.edges.filter { $0.source == id }.map { ($0.target, depth + 1) })
        }
        let horizontal = diagram.direction == .lr || diagram.direction == .rl
        let maxWidth = diagram.nodes.map(\.width).max() ?? 160
        let maxHeight = diagram.nodes.map(\.height).max() ?? 80
        // Passos nunca menores que o nó: nós do mesmo nível não se sobrepõem, mesmo largos ou altos.
        let depthStep = max(240, (horizontal ? maxWidth : maxHeight) + 80)
        let siblingStep = max(140, (horizontal ? maxHeight : maxWidth) + 40)
        var rows: [Int: Int] = [:]
        for index in diagram.nodes.indices {
            let depth = depths[diagram.nodes[index].id] ?? 0
            let row = rows[depth, default: 0]
            rows[depth] = row + 1
            let primary = min(Double(Diagram.Limits.coordinate), Double(depth) * depthStep)
            let secondary = min(Double(Diagram.Limits.coordinate), Double(row) * siblingStep)
            switch diagram.direction {
            case .tb:
                diagram.nodes[index].x = secondary
                diagram.nodes[index].y = primary
            case .bt:
                diagram.nodes[index].x = secondary
                diagram.nodes[index].y = -primary
            case .lr:
                diagram.nodes[index].x = primary
                diagram.nodes[index].y = secondary
            case .rl:
                diagram.nodes[index].x = -primary
                diagram.nodes[index].y = secondary
            }
        }
        // BT e RL geram coordenadas negativas; o quadro do grupo, a prévia e a capa assumem origem (0, 0).
        let minX = diagram.nodes.map(\.x).min() ?? 0
        let minY = diagram.nodes.map(\.y).min() ?? 0
        for index in diagram.nodes.indices {
            diagram.nodes[index].x -= minX
            diagram.nodes[index].y -= minY
        }
    }
}
