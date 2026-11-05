import Foundation
import MuralKit

/// A consulta já interpretada: palavras, frases, exclusões e filtros (`tag:`, `mural:`, `pasta:`, `tipo:`, `cor:`).
public struct SearchQuery: Equatable, Sendable {
    public enum KindFilter: Equatable, Sendable {
        case card(ItemKind)
        case freeText
    }

    public enum Term: Equatable, Sendable {
        case word(String)
        case phrase(String)
        case excluded(String)
        case tag(String)
        case board(String)
        case folder(String)
        case kind(KindFilter)
        case color(TagColor)
    }

    public var terms: [Term]
    public var isEmpty: Bool { terms.isEmpty }

    /// Os nomes e valores dos operadores já passam por `TagName.key`, então "TIPO:Vídeo" e "tipo:video" são o mesmo pedido.
    private static let kindNames: [String: KindFilter] = [
        "nota": .card(.text), "postit": .card(.sticky), "post-it": .card(.sticky), "lista": .card(.checklist),
        "lembrete": .card(.reminder), "foto": .card(.image), "imagem": .card(.image), "image": .card(.image),
        "video": .card(.video), "pdf": .card(.pdf), "link": .card(.link), "musica": .card(.music),
        "music": .card(.music), "contato": .card(.contact), "contact": .card(.contact), "pasta": .card(.folder),
        "audio": .card(.audio), "arquivo": .card(.fileReference), "file": .card(.fileReference), "app": .card(.appLink),
        "folder": .card(.folder), "texto": .freeText, "text": .freeText,
    ]

    private static let colorNames: [String: TagColor] = [
        "vermelho": .red, "red": .red, "laranja": .orange, "orange": .orange, "amarelo": .yellow, "yellow": .yellow,
        "verde": .green, "green": .green, "azul": .blue, "blue": .blue, "roxo": .purple, "purple": .purple,
        "cinza": .gray, "gray": .gray,
    ]

    public init(parsing text: String) {
        var terms: [Term] = []
        let chars = Array(text)
        var i = 0

        /// Lê até a aspa de fechamento (ou o fim do texto, se faltar) e deixa `i` depois dela.
        func readQuoted() -> String {
            var value = ""
            while i < chars.count, chars[i] != "\"" {
                value.append(chars[i])
                i += 1
            }
            if i < chars.count { i += 1 }
            return value
        }

        while i < chars.count {
            if chars[i].isWhitespace {
                i += 1
                continue
            }
            let negated = chars[i] == "-" && i + 1 < chars.count && !chars[i + 1].isWhitespace
            if negated { i += 1 }

            if chars[i] == "\"" {
                i += 1
                let phrase = Self.clean(readQuoted())
                if !phrase.isEmpty { terms.append(negated ? .excluded(phrase) : .phrase(phrase)) }
                continue
            }

            var word = ""
            while i < chars.count, !chars[i].isWhitespace {
                // `nome:"valor com espaço"`: a aspa logo depois dos dois pontos abre o valor.
                if chars[i] == ":", i + 1 < chars.count, chars[i + 1] == "\"", !negated {
                    i += 2
                    let value = readQuoted()
                    if let term = Self.term(name: word, value: value, original: "\(word):\(value)") { terms.append(term) }
                    word = ""
                    break
                }
                word.append(chars[i])
                i += 1
            }
            guard !word.isEmpty else { continue }

            if negated {
                let value = Self.clean(word)
                if !value.isEmpty { terms.append(.excluded(value)) }
            } else if let colon = word.firstIndex(of: ":"), colon != word.startIndex {
                let name = String(word[..<colon])
                let value = String(word[word.index(after: colon)...])
                if let term = Self.term(name: name, value: value, original: word) { terms.append(term) }
            } else {
                let value = Self.clean(word)
                if !value.isEmpty { terms.append(.word(value)) }
            }
        }
        self.terms = terms
    }

    private static func clean(_ text: String) -> String {
        TagName.key(text.trimmingCharacters(in: .whitespacesAndNewlines)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `nil` quando o operador é conhecido mas sem valor (ignorado); operador desconhecido ou valor inválido vira palavra.
    private static func term(name: String, value: String, original: String) -> Term? {
        let key = clean(value)
        let asWord: Term? = clean(original).isEmpty ? nil : .word(clean(original))
        switch TagName.key(name) {
        case "tag", "etiqueta": return key.isEmpty ? nil : .tag(key)
        case "mural", "board": return key.isEmpty ? nil : .board(key)
        case "pasta", "folder": return key.isEmpty ? nil : .folder(key)
        case "tipo", "type":
            if key.isEmpty { return nil }
            return kindNames[key].map(Term.kind) ?? asWord
        case "cor", "color":
            if key.isEmpty { return nil }
            return colorNames[key].map(Term.color) ?? asWord
        default: return asWord
        }
    }
}
