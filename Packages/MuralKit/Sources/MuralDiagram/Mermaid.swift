import Foundation

public enum Mermaid {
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
        let lines = text.components(separatedBy: .newlines)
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
            func fail(_ message: String) -> MermaidError {
                MermaidError(line: number, column: raw.prefix(while: { $0.isWhitespace }).count + 1, message: message)
            }
            if diagram == nil {
                guard let parts = match(#"(?:flowchart|graph)\s+(TB|TD|BT|LR|RL)"#, line) else {
                    throw fail("Cabeçalho de flowchart inválido")
                }
                diagram = Diagram(direction: Diagram.Direction(rawValue: parts[1] == "TD" ? "TB" : parts[1])!)
                continue
            }
            guard var current = diagram else { continue }
            if let parts = match(#"style\s+([A-Za-z_][A-Za-z0-9_]*)\s+(.+)"#, line) {
                var style = Diagram.Style()
                var seen = Set<String>()
                for property in parts[2].split(separator: ",", omittingEmptySubsequences: false) {
                    let pair = property.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
                    guard pair.count == 2 else { throw fail("Estilo inválido") }
                    let key = pair[0].trimmingCharacters(in: .whitespaces)
                    let value = pair[1].trimmingCharacters(in: .whitespaces)
                    guard seen.insert(key).inserted,
                        match(#"(?:#[0-9a-fA-F]{3}(?:[0-9a-fA-F]{3})?|[A-Za-z]+)"#, value) != nil
                    else { throw fail("Cor ou propriedade inválida") }
                    switch key {
                    case "fill": style.fill = value
                    case "stroke": style.stroke = value
                    case "color": style.color = value
                    default: throw fail("Propriedade de estilo não suportada")
                    }
                }
                styles.append((number, parts[1], style))
            } else if let parts = match(
                #"([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))?\s*(-->|---)\s*(?:\|([^|\[\]{}()]+)\|\s*)?([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))?"#, line)
            {
                for start in [1, 7] {
                    let id = parts[start]
                    ensureNode(id, &current)
                    let labels = Array(parts[(start + 1)...(start + 3)])
                    if let shapeIndex = labels.firstIndex(where: { !$0.isEmpty }) {
                        guard defined.insert(id).inserted else { throw fail("Nó declarado mais de uma vez") }
                        let index = current.nodes.firstIndex { $0.id == id }!
                        current.nodes[index].shape = [Diagram.Shape.rectangle, .diamond, .circle][shapeIndex]
                        current.nodes[index].label = labels[shapeIndex]
                    }
                }
                current.edges.append(
                    .init(source: parts[1], target: parts[7], label: parts[6].isEmpty ? nil : parts[6], arrow: parts[5] == "-->"))
            } else if let parts = match(
                #"([A-Za-z_][A-Za-z0-9_]*)(?:\[([^\[\]{}()|]+)\]|\{([^\[\]{}()|]+)\}|\(\(([^\[\]{}()|]+)\)\))"#, line)
            {
                guard defined.insert(parts[1]).inserted else { throw fail("Nó declarado mais de uma vez") }
                ensureNode(parts[1], &current)
                let index = current.nodes.firstIndex { $0.id == parts[1] }!
                current.nodes[index].shape = !parts[2].isEmpty ? .rectangle : (!parts[3].isEmpty ? .diamond : .circle)
                current.nodes[index].label = [parts[2], parts[3], parts[4]].first(where: { !$0.isEmpty })!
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

    public static func export(_ diagram: Diagram) throws -> String {
        guard diagram.nodes.count <= 1_000, diagram.edges.count <= 3_000,
            diagram.nodes.allSatisfy({ node in
                node.label.utf8.count <= 4_096 && node.x.isFinite && node.y.isFinite &&
                    node.width.isFinite && node.width > 0 && node.height.isFinite && node.height > 0 &&
                    node.fontSize.isFinite && node.fontSize > 0
            }),
            diagram.edges.allSatisfy({ ($0.label?.utf8.count ?? 0) <= 4_096 })
        else { throw MermaidError(line: 1, column: 1, message: "Diagrama possui valores inválidos ou excede os limites") }
        var lines = ["flowchart \(diagram.direction.rawValue)"]
        for node in diagram.nodes {
            guard match(#"[A-Za-z_][A-Za-z0-9_]*"#, node.id) != nil,
                match(#"[^\[\]{}()|\r\n]+"#, node.label) != nil
            else {
                throw MermaidError(line: 1, column: 1, message: "Identificador ou texto não representável em Mermaid")
            }
            let label: String
            switch node.shape {
            case .rectangle: label = "[\(node.label)]"
            case .diamond: label = "{\(node.label)}"
            case .circle: label = "((\(node.label)))"
            }
            lines.append("    \(node.id)\(label)")
        }
        for edge in diagram.edges {
            if let label = edge.label, match(#"[^|\[\]{}()\r\n]+"#, label) == nil {
                throw MermaidError(line: 1, column: 1, message: "Texto de conexão não representável em Mermaid")
            }
            let label = edge.label.map { "|\($0)|" } ?? ""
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
        var rows: [Int: Int] = [:]
        for index in diagram.nodes.indices {
            let depth = depths[diagram.nodes[index].id] ?? 0
            let row = rows[depth, default: 0]
            rows[depth] = row + 1
            let primary = Double(depth) * 240
            let secondary = Double(row) * 140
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
    }
}
