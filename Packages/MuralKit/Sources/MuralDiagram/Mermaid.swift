import Foundation

public enum Mermaid {
    private static let quoteRegex = try! NSRegularExpression(pattern: #""([^"]*)""#)

    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            result.range == NSRange(text.startIndex..., in: text)
        else { return nil }
        return (0..<result.numberOfRanges).map { index in
            guard let range = Range(result.range(at: index), in: text) else { return "" }
            return String(text[range])
        }
    }

    public static func parse(_ text: String) throws -> Diagram {
        guard text.utf8.count <= 1_048_576 else {
            throw MermaidError(line: 1, column: 1, message: "Diagrama excede o limite de tamanho")
        }
        // "\r\n" é um quebra só; sem isto o separador por `.newlines` o contaria duas vezes e os diagnósticos dobrariam a linha.
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines)
        var diagram: Diagram?
        var styles: [(Int, String, Diagram.Style)] = []
        var defined = Set<String>()
        func ensureNode(_ id: String, _ diagram: inout Diagram) {
            if !diagram.nodes.contains(where: { $0.id == id }) {
                diagram.nodes.append(.init(id: id, label: id))
            }
        }
        for (offset, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("%%") { continue }
            let number = offset + 1
            func fail(_ message: String, near fragment: String? = nil) -> MermaidError {
                var column = raw.prefix(while: { $0.isWhitespace }).count + 1
                if let fragment, let range = raw.range(of: fragment) {
                    column = raw.distance(from: raw.startIndex, to: range.lowerBound) + 1
                }
                return MermaidError(line: number, column: column, message: message)
            }
            guard !line.contains("\u{1}") else { throw fail("Caractere de controle não suportado") }
            // Textos entre aspas viram marcadores, para o resto da linha seguir as regras sem aspas; voltam ao valor ao atribuir.
            var quoted: [String] = []
            let flat = quoteRegex.matches(in: line, range: NSRange(line.startIndex..., in: line)).reversed().reduce(line) { text, hit in
                guard let whole = Range(hit.range, in: text), let inner = Range(hit.range(at: 1), in: text) else { return text }
                quoted.append(String(text[inner]).replacingOccurrences(of: "#quot;", with: "\""))
                return text.replacingCharacters(in: whole, with: "\u{1}\(quoted.count - 1)\u{1}")
            }
            func restore(_ label: String) -> String {
                var result = label
                for (index, value) in quoted.enumerated() { result = result.replacingOccurrences(of: "\u{1}\(index)\u{1}", with: value) }
                return result
            }
            if diagram == nil {
                guard let parts = match(#"(?:flowchart|graph)\s+(TB|TD|BT|LR|RL)"#, line) else {
                    throw fail("Cabeçalho de flowchart inválido")
                }
                diagram = Diagram(direction: Diagram.Direction(rawValue: parts[1] == "TD" ? "TB" : parts[1])!)
                continue
            }
            guard var current = diagram else { continue }
            if let parts = match(#"style\s+([A-Za-z_][A-Za-z0-9_]*)\s+(.+)"#, flat) {
                var style = Diagram.Style()
                var seen = Set<String>()
                for property in parts[2].split(separator: ",", omittingEmptySubsequences: false) {
                    let pair = property.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                    guard pair.count == 2 else { throw fail("Estilo inválido") }
                    let key = pair[0].trimmingCharacters(in: .whitespaces)
                    let value = pair[1].trimmingCharacters(in: .whitespaces)
                    guard seen.insert(key).inserted else { throw fail("Propriedade de estilo repetida", near: key) }
                    // O desenho só entende #RRGGBB: #RGB é expandido aqui e nomes de cor são recusados com o lugar do erro.
                    guard let hex = match(#"#([0-9a-fA-F]{6}|[0-9a-fA-F]{3})"#, value)?[1] else {
                        throw fail("Cor inválida: use #RGB ou #RRGGBB", near: value)
                    }
                    let color = "#" + (hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex)
                    switch key {
                    case "fill": style.fill = color
                    case "stroke": style.stroke = color
                    case "color": style.color = color
                    default: throw fail("Propriedade de estilo não suportada", near: key)
                    }
                }
                styles.append((number, parts[1], style))
            } else if let parts = match(
                #"([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))?\s*(-->|---)\s*(?:\|([^|\[\]{}()]+)\|\s*)?([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))?"#,
                flat)
            {
                for start in [1, 7] {
                    let id = parts[start]
                    ensureNode(id, &current)
                    let labels = Array(parts[(start + 1)...(start + 3)])
                    if let shapeIndex = labels.firstIndex(where: { !$0.isEmpty }) {
                        guard defined.insert(id).inserted else { throw fail("Nó declarado mais de uma vez") }
                        let index = current.nodes.firstIndex { $0.id == id }!
                        current.nodes[index].shape = [Diagram.Shape.rectangle, .diamond, .circle][shapeIndex]
                        current.nodes[index].label = restore(labels[shapeIndex])
                    }
                }
                current.edges.append(
                    .init(source: parts[1], target: parts[7], label: parts[6].isEmpty ? nil : restore(parts[6]), arrow: parts[5] == "-->"))
            } else if let parts = match(
                #"([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))"#, flat)
            {
                guard defined.insert(parts[1]).inserted else { throw fail("Nó declarado mais de uma vez") }
                ensureNode(parts[1], &current)
                let index = current.nodes.firstIndex { $0.id == parts[1] }!
                current.nodes[index].shape = !parts[2].isEmpty ? .rectangle : (!parts[3].isEmpty ? .diamond : .circle)
                current.nodes[index].label = restore([parts[2], parts[3], parts[4]].first(where: { !$0.isEmpty })!)
            } else {
                throw fail("Sintaxe não suportada")
            }
            guard current.nodes.count <= 1_000, current.edges.count <= 3_000,
                current.nodes.allSatisfy({ $0.label.utf8.count <= 4_096 }),
                current.edges.allSatisfy({ ($0.label?.utf8.count ?? 0) <= 4_096 }),
                styles.count <= 1_000
            else { throw fail("Diagrama excede os limites suportados") }
            diagram = current
        }
        guard var result = diagram else { throw MermaidError(line: 1, column: 1, message: "Cabeçalho ausente") }
        for (line, id, style) in styles {
            guard let index = result.nodes.firstIndex(where: { $0.id == id }) else {
                throw MermaidError(line: line, column: 1, message: "Estilo para nó inexistente")
            }
            result.nodes[index].style = style
        }
        layout(&result)
        return result
    }

    /// Texto entre aspas: as aspas internas viram `#quot;` (a forma do Mermaid) e quebras de linha viram espaço, porque a
    /// sintaxe aceita um nó por linha. Entre aspas, `() [] {} |` e o texto vazio são válidos.
    private static func quote(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(
            of: "\r", with: " ")
        return "\"" + flat.replacingOccurrences(of: "\"", with: "#quot;") + "\""
    }

    public static func export(_ diagram: Diagram) throws -> String {
        guard diagram.nodes.count <= 1_000, diagram.edges.count <= 3_000,
            diagram.nodes.allSatisfy({ node in
                node.label.utf8.count <= 4_096 && node.x.isFinite && node.y.isFinite && node.width.isFinite && node.width > 0
                    && node.height.isFinite && node.height > 0 && node.fontSize.isFinite && node.fontSize > 0
            }),
            diagram.edges.allSatisfy({ ($0.label?.utf8.count ?? 0) <= 4_096 })
        else { throw MermaidError(line: 1, column: 1, message: "Diagrama possui valores inválidos ou excede os limites") }
        var lines = ["flowchart \(diagram.direction.rawValue)"]
        for node in diagram.nodes {
            guard match(#"[A-Za-z_][A-Za-z0-9_]*"#, node.id) != nil else {
                throw MermaidError(line: 1, column: 1, message: "O identificador \"\(node.id)\" não é representável em Mermaid")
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
        guard Set(parsed.nodes.map(\.id)).count == diagram.nodes.count,
            parsed.edges.count == diagram.edges.count,
            Set(diagram.nodes.map(\.id)).count == diagram.nodes.count,
            diagram.edges.allSatisfy({ edge in
                diagram.nodes.contains { $0.id == edge.source } && diagram.nodes.contains { $0.id == edge.target }
            })
        else {
            throw MermaidError(line: 1, column: 1, message: "Estrutura de diagrama inválida")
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
            let primary = Double(depth) * depthStep
            let secondary = Double(row) * siblingStep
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
