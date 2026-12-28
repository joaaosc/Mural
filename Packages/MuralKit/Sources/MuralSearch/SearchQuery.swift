import Foundation
import MuralKit

/// A consulta já interpretada: palavras, frases, exclusões e filtros (`tag:`, `mural:`, `pasta:`, `tipo:`, `cor:`), o escopo por
/// campo (`título:`, `texto:`, `legenda:`, `link:`), os filtros de conteúdo (`tem:`, `tarefa:`), em E dentro de cada lado e em OU entre
/// os lados (`OU`, `OR` ou `|`).
public struct SearchQuery: Equatable, Sendable {
    public enum KindFilter: Equatable, Sendable {
        case card(ItemKind)
        case freeText
    }

    /// O que `tem:` e `tarefa:` pedem do cartão.
    public enum ContentFilter: Equatable, Sendable {
        case attachment, link, tag, caption
        /// PDF com ao menos um trecho destacado.
        case highlight
        /// Lista com ao menos uma tarefa; `openTask` e `doneTask` pedem uma nesse estado.
        case task, openTask, doneTask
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
        /// O termo só conta se aparecer naquele campo (`título:`, `texto:`, `legenda:`, `link:`).
        case field(SearchField, String)
        case has(ContentFilter)
    }

    /// Os lados do OU: o cartão passa quando casa com TODOS os termos de PELO MENOS um lado. Sem OU há um lado só. Lado sem termo
    /// (só operadores sem valor) é descartado, então uma consulta sem nenhum termo tem a lista vazia.
    public var alternatives: [[Term]]
    /// Todos os termos de todos os lados, na ordem em que foram escritos; sem OU é a lista de sempre.
    public var terms: [Term] { alternatives.flatMap { $0 } }
    public var isEmpty: Bool { alternatives.isEmpty }

    /// Um pedaço da consulta ainda sem agrupar: um termo (`nil` quando o operador não tem valor e some) ou um possível OU, com a
    /// palavra em que ele vira quando não separa nada.
    private enum Piece {
        case term(Term?)
        case or(literal: String)
    }

    /// Os nomes e valores dos operadores já passam por `TagName.key`, então "TIPO:Vídeo" e "tipo:video" são o mesmo pedido.
    private static let kindNames: [String: KindFilter] = [
        "nota": .card(.text), "note": .card(.text), "postit": .card(.sticky), "post-it": .card(.sticky),
        "adesiva": .card(.sticky), "adesivas": .card(.sticky), "nota adesiva": .card(.sticky),
        "notas adesivas": .card(.sticky), "sticky": .card(.sticky), "sticky note": .card(.sticky),
        "lista": .card(.checklist),
        "lembrete": .card(.reminder), "foto": .card(.image), "imagem": .card(.image), "image": .card(.image),
        "video": .card(.video), "pdf": .card(.pdf), "link": .card(.link), "musica": .card(.music),
        "music": .card(.music), "contato": .card(.contact), "contact": .card(.contact), "pasta": .card(.folder),
        "audio": .card(.audio), "arquivo": .card(.fileReference), "file": .card(.fileReference), "app": .card(.appLink),
        "folder": .card(.folder), "texto": .freeText, "text": .freeText, "livro": .card(.book), "book": .card(.book),
        "tabela": .card(.table), "table": .card(.table), "funcao": .card(.plot), "function": .card(.plot),
    ]

    private static let colorNames: [String: TagColor] = [
        "vermelho": .red, "red": .red, "laranja": .orange, "orange": .orange, "amarelo": .yellow, "yellow": .yellow,
        "verde": .green, "green": .green, "azul": .blue, "blue": .blue, "roxo": .purple, "purple": .purple,
        "cinza": .gray, "gray": .gray,
    ]

    private static let contentNames: [String: ContentFilter] = [
        "anexo": .attachment, "attachment": .attachment, "link": .link, "etiqueta": .tag, "tag": .tag, "legenda": .caption,
        "caption": .caption, "tarefa": .task, "task": .task, "destaque": .highlight, "highlight": .highlight,
    ]

    private static let taskStateNames: [String: ContentFilter] = [
        "aberta": .openTask, "open": .openTask, "feita": .doneTask, "done": .doneTask,
    ]

    public init(parsing text: String) {
        var pieces: [Piece] = []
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
            // `|` separa sempre fora das aspas, colado ou não ("casa|quintal").
            if chars[i] == "|" {
                pieces.append(.or(literal: "|"))
                i += 1
                continue
            }
            let negated = chars[i] == "-" && i + 1 < chars.count && !chars[i + 1].isWhitespace && chars[i + 1] != "|"
            if negated { i += 1 }

            if chars[i] == "\"" {
                i += 1
                let phrase = Self.clean(readQuoted())
                pieces.append(.term(phrase.isEmpty ? nil : (negated ? .excluded(phrase) : .phrase(phrase))))
                continue
            }

            var word = ""
            while i < chars.count, !chars[i].isWhitespace, chars[i] != "|" {
                // `nome:"valor com espaço"`: a aspa logo depois dos dois pontos abre o valor.
                if chars[i] == ":", i + 1 < chars.count, chars[i + 1] == "\"", !negated {
                    i += 2
                    let value = readQuoted()
                    pieces.append(.term(Self.term(name: word, value: value, original: "\(word):\(value)")))
                    word = ""
                    break
                }
                word.append(chars[i])
                i += 1
            }
            guard !word.isEmpty else { continue }

            if negated {
                let value = Self.clean(word)
                if !value.isEmpty { pieces.append(.term(.excluded(value))) }
            } else if let colon = word.firstIndex(of: ":"), colon != word.startIndex {
                let name = String(word[..<colon])
                let value = String(word[word.index(after: colon)...])
                pieces.append(.term(Self.term(name: name, value: value, original: word)))
            } else if word == "OU" || word == "OR" {
                // Só em maiúsculas: "ou" e "or" continuam palavras comuns.
                pieces.append(.or(literal: word))
            } else {
                let value = Self.clean(word)
                if !value.isEmpty { pieces.append(.term(.word(value))) }
            }
        }

        // shortcut: sem parênteses, o E prende mais que o OU ("a b OU c" = "(a E b) OU c"); agrupar de outro jeito pede uma árvore
        // de expressões, quando alguém precisar.
        var sides: [[Term]] = [[]]
        for (index, piece) in pieces.enumerated() {
            switch piece {
            case .term(let term):
                if let term { sides[sides.count - 1].append(term) }
            case .or(let literal):
                if Self.separates(pieces, at: index) {
                    sides.append([])
                } else {
                    sides[sides.count - 1].append(.word(Self.clean(literal)))
                }
            }
        }
        alternatives = sides.filter { !$0.isEmpty }
    }

    /// Um OU só separa lados quando há um pedaço de cada lado: no começo, no fim ou ao lado de outro OU ele vira palavra comum,
    /// para nada sumir da busca enquanto a pessoa digita.
    private static func separates(_ pieces: [Piece], at index: Int) -> Bool {
        guard index > 0, index + 1 < pieces.count else { return false }
        if case .or = pieces[index - 1] { return false }
        if case .or = pieces[index + 1] { return false }
        return true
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
        case "titulo", "title": return key.isEmpty ? nil : .field(.title, key)
        case "texto", "text": return key.isEmpty ? nil : .field(.text, key)
        case "legenda", "caption": return key.isEmpty ? nil : .field(.caption, key)
        case "link": return key.isEmpty ? nil : .field(.link, key)
        case "tem", "has":
            if key.isEmpty { return nil }
            return contentNames[key].map(Term.has) ?? asWord
        case "tarefa", "task":
            if key.isEmpty { return nil }
            return taskStateNames[key].map(Term.has) ?? asWord
        default: return asWord
        }
    }
}
