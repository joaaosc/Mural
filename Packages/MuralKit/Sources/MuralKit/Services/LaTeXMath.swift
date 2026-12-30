import Foundation

/// Reconhece fórmulas LaTeX em texto Markdown (`$…$` na linha e `$$…$$` em bloco) sem confundir valores em dinheiro nem código.
///
/// Mora no `MuralKit` para permanecer puro, `Sendable` e independente de AppKit ou do motor gráfico: a interface e a exportação
/// usam a mesma segmentação, e o texto original continua sendo a única fonte salva no `.mural`.
public enum LaTeXMath {
    public enum DisplayMode: Equatable, Hashable, Sendable {
        case inline
        case display
    }

    public struct Formula: Equatable, Hashable, Sendable {
        /// Código LaTeX sem os delimitadores `$` / `$$`.
        public let latex: String
        public let mode: DisplayMode
        /// Trecho original com delimitadores, devolvido como texto literal quando a fórmula for inválida.
        public let raw: String

        public init(latex: String, mode: DisplayMode, raw: String) {
            self.latex = latex
            self.mode = mode
            self.raw = raw
        }
    }

    public enum Segment: Equatable, Hashable, Sendable {
        case text(String)
        case math(Formula)
    }

    /// Confere rapidamente se `source` contém ao menos uma fórmula válida fora de cercas de código e de código em linha.
    /// Notas comuns (e valores como "R$ 5 e R$ 10") devolvem `false` sem custo de layout extra.
    public static func containsMath(in source: String) -> Bool {
        guard source.contains("$") else { return false }
        var inFence = false
        var fenceCharacter: Character = "`"
        var fenceLength = 0
        var paragraph: [Substring] = []

        func flushParagraph() -> Bool {
            guard !paragraph.isEmpty else { return false }
            let block = paragraph.joined(separator: "\n")
            paragraph.removeAll(keepingCapacity: true)
            guard block.contains("$") else { return false }
            return parse(block).contains {
                if case .math = $0 { return true }
                return false
            }
        }

        for line in source.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
            if inFence {
                let count = trimmed.prefix(while: { $0 == fenceCharacter }).count
                if count >= fenceLength, trimmed.dropFirst(count).allSatisfy({ $0 == " " || $0 == "\t" }) {
                    inFence = false
                }
                continue
            }
            if let first = trimmed.first, first == "`" || first == "~" {
                let count = trimmed.prefix(while: { $0 == first }).count
                if count >= 3 {
                    if flushParagraph() { return true }
                    inFence = true
                    fenceCharacter = first
                    fenceLength = count
                    continue
                }
            }
            if trimmed.isEmpty {
                if flushParagraph() { return true }
            } else {
                paragraph.append(line)
            }
        }
        return flushParagraph()
    }

    /// Separa um bloco de texto Markdown em trechos de texto e fórmulas (`$…$` e `$$…$$`).
    ///
    /// Regras inspiradas em Pandoc/GFM para não disparar em moeda:
    /// - `\$`, código em linha (`` `…` ``) e `$$$` ficam literais.
    /// - `$…$` em linha não abre logo após letra ou dígito (`R$5`, `US$10`), não abre com espaço logo depois (`R$ 5`),
    ///   não atravessa quebra de linha nem outro `$` sem escape, não fecha com espaço antes e não fecha encostado em algarismo
    ///   ou em outro nome (`$5-$10`, `$HOME/bin:$PATH`).
    /// - O endereço de um link (`[texto](endereço)` e `<https://…>`) fica literal.
    /// - `$$…$$` pode ocupar uma ou mais linhas dentro do mesmo bloco, mas não atravessa linha em branco.
    public static func parse(_ text: String) -> [Segment] {
        guard text.contains("$") else { return text.isEmpty ? [] : [.text(text)] }
        let chars = Array(text)
        let count = chars.count
        var segments: [Segment] = []
        var buffer = ""
        var index = 0
        var hasMath = false

        func flushBuffer() {
            guard !buffer.isEmpty else { return }
            segments.append(.text(buffer))
            buffer.removeAll(keepingCapacity: true)
        }

        while index < count {
            let current = chars[index]

            // Escape de Markdown (`\$`, `\\`, `` \` ``): mantém literal para o leitor de Markdown resolver depois.
            if current == "\\", index + 1 < count {
                let next = chars[index + 1]
                if next == "$" || next == "\\" || next == "`" {
                    buffer.append(current)
                    buffer.append(next)
                    index += 2
                    continue
                }
            }

            // Código em linha (`` `…` `` ou múltiplas crases): tudo dentro fica literal.
            if current == "`" {
                let ticks = runLength(of: "`", in: chars, from: index)
                if let close = findClosingBackticks(ticks, in: chars, from: index + ticks) {
                    buffer.append(contentsOf: chars[index..<(close + ticks)])
                    index = close + ticks
                } else {
                    buffer.append(contentsOf: chars[index..<(index + ticks)])
                    index += ticks
                }
                continue
            }

            if let end = addressEnd(in: chars, from: index) {
                buffer.append(contentsOf: chars[index..<end])
                index = end
                continue
            }

            if current == "$" {
                let dollars = runLength(of: "$", in: chars, from: index)
                if dollars >= 3 {
                    buffer.append(contentsOf: chars[index..<(index + dollars)])
                    index += dollars
                    continue
                }
                if dollars == 2 {
                    if let match = matchDisplayMath(in: chars, from: index) {
                        flushBuffer()
                        segments.append(.math(match.formula))
                        hasMath = true
                        index = match.nextIndex
                        continue
                    }
                    buffer.append("$$")
                    index += 2
                    continue
                }
                if let match = matchInlineMath(in: chars, from: index) {
                    flushBuffer()
                    segments.append(.math(match.formula))
                    hasMath = true
                    index = match.nextIndex
                    continue
                }
                buffer.append("$")
                index += 1
                continue
            }

            buffer.append(current)
            index += 1
        }

        guard hasMath else { return text.isEmpty ? [] : [.text(text)] }
        flushBuffer()
        return segments
    }

    /// Gera uma descrição falável para VoiceOver a partir do LaTeX, usando símbolos matemáticos Unicode que o leitor de tela
    /// pronuncia naturalmente nos cinco idiomas do app (sem ler barras invertidas nem chaves).
    public static func spokenDescription(for latex: String) -> String {
        let chars = Array(latex)
        var cursor = 0
        let converted = convertSpoken(chars, cursor: &cursor, stopAtBrace: false)
        let collapsed = converted.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.isEmpty ? latex : collapsed
    }
}

// MARK: - Varredura de delimitadores

extension LaTeXMath {
    private struct Match {
        let formula: Formula
        let nextIndex: Int
    }

    private static func runLength(of target: Character, in chars: [Character], from start: Int) -> Int {
        var end = start
        while end < chars.count, chars[end] == target { end += 1 }
        return end - start
    }

    private static func findClosingBackticks(_ length: Int, in chars: [Character], from start: Int) -> Int? {
        var index = start
        while index < chars.count {
            if chars[index] == "`" {
                let run = runLength(of: "`", in: chars, from: index)
                if run == length { return index }
                index += run
                continue
            }
            index += 1
        }
        return nil
    }

    private static func matchDisplayMath(in chars: [Character], from start: Int) -> Match? {
        let count = chars.count
        var index = start + 2
        while index < count {
            if chars[index] == "\\", index + 1 < count {
                index += 2
                continue
            }
            if chars[index] == "$" {
                let run = runLength(of: "$", in: chars, from: index)
                if run == 2 {
                    let inner = String(chars[(start + 2)..<index])
                    let trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty, !containsBlankLine(inner) else { return nil }
                    let raw = String(chars[start..<(index + 2)])
                    return Match(formula: Formula(latex: trimmed, mode: .display, raw: raw), nextIndex: index + 2)
                }
                index += run
                continue
            }
            index += 1
        }
        return nil
    }

    private static func matchInlineMath(in chars: [Character], from start: Int) -> Match? {
        let count = chars.count
        guard start + 1 < count else { return nil }
        if start > 0, chars[start - 1].isWordLike { return nil }
        let afterOpen = chars[start + 1]
        guard !afterOpen.isWhitespace, !afterOpen.isNewline else { return nil }

        var index = start + 1
        while index < count {
            let current = chars[index]
            if current.isNewline { return nil }
            if current == "\\", index + 1 < count {
                index += 2
                continue
            }
            if current == "$" {
                // Não atravessa um `$` sem escape: evita ligar um valor em dinheiro ("$5") a uma fórmula adiante ("$x$").
                let run = runLength(of: "$", in: chars, from: index)
                guard run == 1, index > start + 1 else { return nil }
                let beforeClose = chars[index - 1]
                guard !beforeClose.isWhitespace, canClose(before: chars[(index + 1)...]) else { return nil }
                let inner = String(chars[(start + 1)..<index])
                let raw = String(chars[start...index])
                return Match(formula: Formula(latex: inner, mode: .inline, raw: raw), nextIndex: index + 1)
            }
            index += 1
        }
        return nil
    }

    /// Se o `$` que fecha pode ter `rest` colado nele. Um sufixo curto é da frase (`$n$th`, `$n$te`); algarismo, `{`, maiúscula ou uma
    /// palavra é outro valor em dinheiro ou outra variável de terminal (`$5-$10`, `$A:${B}`, `$HOME/bin:$PATH`).
    private static func canClose(before rest: ArraySlice<Character>) -> Bool {
        guard rest.first != "{" else { return false }
        let word = rest.prefix(3).prefix { $0.isASCIILetter || $0.isASCIIDigit || $0 == "_" }
        return word.count <= 2 && word.allSatisfy { ("a"..."z").contains($0) }
    }

    /// Onde termina o endereço de um link que comece em `start` (`](endereço)`, `](endereço "título")` ou `<https://…>`): ali o cifrão é
    /// do endereço, não de uma fórmula.
    private static func addressEnd(in chars: [Character], from start: Int) -> Int? {
        var index = start + 1
        if chars[start] == "<" {
            while index < chars.count, !chars[index].isWhitespace, !"<>".contains(chars[index]) { index += 1 }
            return index < chars.count && chars[index] == ">" && chars[start..<index].contains(":") ? index + 1 : nil
        }
        guard chars[start] == "]", index < chars.count, chars[index] == "(" else { return nil }
        var depth = 0
        // O Markdown aceita até 32 parênteses abertos; parar aí também mantém a leitura linear num texto só de `](`.
        while index < chars.count, depth <= 32 {
            let current = chars[index]
            if current.isWhitespace {
                let next = chars[index...].first { !$0.isWhitespace }
                return depth == 1 && (next == "\"" || next == "'" || next == ")") ? index : nil
            }
            if current == "(" { depth += 1 }
            if current == ")" { depth -= 1 }
            index += current == "\\" ? 2 : 1
            if depth == 0 { return index }
        }
        return nil
    }

    private static func containsBlankLine(_ text: String) -> Bool {
        var previousWasEmpty = false
        for line in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let isEmpty = line.allSatisfy { $0 == " " || $0 == "\t" }
            if isEmpty, previousWasEmpty { return true }
            previousWasEmpty = isEmpty
        }
        return false
    }
}

// MARK: - Fórmulas dentro do Markdown em linha

extension LaTeXMath {
    /// A posição da fórmula na lista que `markdown(_:)` devolve junto do texto.
    public enum FormulaIndex: AttributedStringKey {
        public typealias Value = Int
        public static let name = "MuralKit.LaTeXMath.formulaIndex"
    }

    /// Lê o Markdown em linha de `text` inteiro, com cada fórmula protegida: ela entra na leitura como um caractere só e volta como o texto
    /// original, com o negrito ou o link que a envolvem e com `FormulaIndex`. Ler os trechos entre as fórmulas um a um deixaria à vista os
    /// sinais de um negrito ou link que atravessa uma delas.
    public static func markdown(_ text: String) -> (text: AttributedString, formulas: [Formula]) {
        var source = ""
        var formulas: [Formula] = []
        var positions: [Unicode.Scalar: Int] = [:]
        // Caracteres de uso privado que o texto não usa: ícones de terminal colados numa nota também moram nessa faixa.
        let taken = Set(text.unicodeScalars.lazy.filter { $0.value >= 0xF0000 })
        var marks = (0xF0000...0xFFFFD).lazy.compactMap { Unicode.Scalar($0 as UInt32) }.filter { !taken.contains($0) }.makeIterator()
        for segment in parse(text) {
            switch segment {
            case .text(let chunk):
                source += chunk
            case .math(let formula):
                guard let mark = marks.next() else {
                    source += formula.raw
                    continue
                }
                positions[mark] = formulas.count
                formulas.append(formula)
                source.unicodeScalars.append(mark)
            }
        }
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible)
        let parsed = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
        guard !formulas.isEmpty else { return (parsed, []) }

        var result = AttributedString()
        var start = parsed.startIndex
        for index in parsed.unicodeScalars.indices {
            guard let position = positions[parsed.unicodeScalars[index]] else { continue }
            result.append(parsed[start..<index])
            var formula = AttributedString(formulas[position].raw, attributes: parsed.runs[index].attributes)
            formula[FormulaIndex.self] = position
            result.append(formula)
            start = parsed.unicodeScalars.index(after: index)
        }
        result.append(parsed[start...])
        return (result, formulas)
    }
}

// MARK: - Níveis da fórmula

extension LaTeXMath {
    /// Níveis abertos ao mesmo tempo que o motor desenha sem pesar: o tempo dele cresce com o quadrado dos níveis, e centenas estouram a
    /// pilha.
    private static let maximumLevels = 64

    /// Se `latex` empilha níveis demais para ser desenhada; uma fórmula de verdade raramente passa de dez.
    ///
    /// Conta por cima, porque o motor aceita argumento sem chaves (`\sqrt\sqrt 2`, `\frac1\frac12`): um comando segura o seu nível até
    /// receber dois argumentos, e um grupo (`{`, `\left`, `\begin`) até fechar.
    public static func isTooNested(_ latex: String) -> Bool {
        // Um nível positivo é um comando e quantos argumentos lhe faltam; os outros só fecham com o seu par.
        let group = 0
        let option = -1
        let fraction = -2
        var levels: [Int] = []

        func endArgument() {
            while let missing = levels.last, missing > 0 {
                levels.removeLast()
                if missing > 1 { return levels.append(missing - 1) }
            }
        }
        func dropLevels(while isOpen: (Int) -> Bool) {
            while let last = levels.last, isOpen(last) { levels.removeLast() }
        }
        func closeGroup() {
            dropLevels { $0 != group }
            _ = levels.popLast()
            endArgument()
        }

        let chars = Array(latex)
        var index = 0
        while index < chars.count {
            let current = chars[index]
            index += 1
            switch current {
            case "{":
                levels.append(group)
            case "}":
                closeGroup()
            case "[" where (levels.last ?? group) > 0:
                levels.append(option)
            case "]" where levels.last(where: { $0 <= 0 }) == option:
                dropLevels { $0 != option }
                levels.removeLast()
            case "^", "_":
                dropLevels { $0 > 0 }
                levels.append(1)
            case "&":
                dropLevels { $0 != group }
            case "\\":
                let start = index
                while index < chars.count, chars[index].isASCIILetter { index += 1 }
                guard index > start else {
                    if index < chars.count, chars[index] == "\\" { dropLevels { $0 != group } } else { endArgument() }
                    index += 1
                    continue
                }
                let command = String(chars[start..<index])
                switch command {
                case "left", "mleft":
                    levels.append(group)
                case "right", "mright":
                    closeGroup()
                case "begin", "end":
                    // O nome do ambiente não é argumento de ninguém.
                    index = (chars[index...].firstIndex(of: "}") ?? chars.count - 1) + 1
                    if command == "begin" { levels.append(group) } else { closeGroup() }
                case "over", "atop", "choose", "brack", "brace":
                    levels.append(fraction)
                default:
                    if spokenSymbols[command] != nil {
                        endArgument()
                    } else if !ignoredCommands.contains(command) {
                        levels.append(unwrappedGroupCommands.contains(command) ? 1 : 2)
                    }
                }
            default:
                if !current.isWhitespace { endArgument() }
            }
            if levels.count > maximumLevels { return true }
        }
        return false
    }
}

// MARK: - Texto falável para VoiceOver

extension LaTeXMath {
    private static let spokenSymbols: [String: String] = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε",
        "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "θ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "varpi": "π", "rho": "ρ",
        "varrho": "ρ", "sigma": "σ", "varsigma": "ς", "tau": "τ", "upsilon": "υ", "phi": "φ",
        "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω",
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π",
        "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        "nabla": "∇", "partial": "∂", "infty": "∞", "times": "×", "cdot": "·", "div": "÷",
        "pm": "±", "mp": "∓", "neq": "≠", "ne": "≠", "leq": "≤", "le": "≤", "geq": "≥", "ge": "≥",
        "approx": "≈", "equiv": "≡", "sim": "∼", "propto": "∝", "circ": "°", "deg": "°",
        "sum": "∑", "prod": "∏", "int": "∫", "oint": "∮", "to": "→", "rightarrow": "→",
        "leftarrow": "←", "leftrightarrow": "↔", "Rightarrow": "⇒", "Leftarrow": "⇐",
        "Leftrightarrow": "⇔", "mapsto": "↦", "in": "∈", "notin": "∉", "subset": "⊂",
        "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇", "cup": "∪", "cap": "∩",
        "forall": "∀", "exists": "∃", "neg": "¬", "land": "∧", "lor": "∨",
        "ldots": "…", "dots": "…", "cdots": "…", "cdotp": "·", "quad": " ", "qquad": " ",
        "degree": "°", "hbar": "ℏ", "ell": "ℓ", "Re": "Re", "Im": "Im",
    ]

    private static let unwrappedGroupCommands: Set<String> = [
        "mathrm", "mathit", "mathbf", "mathsf", "mathtt", "mathcal", "mathbb", "mathfrak",
        "text", "textbf", "textit", "textrm", "operatorname", "boldsymbol", "bm", "rm", "bf", "it",
    ]

    private static let ignoredCommands: Set<String> = [
        "left", "right", "big", "Big", "bigg", "Bigg", "displaystyle", "textstyle", "scriptstyle",
        "limits", "nolimits",
    ]

    private static func convertSpoken(_ chars: [Character], cursor: inout Int, stopAtBrace: Bool) -> String {
        var result = ""
        while cursor < chars.count {
            let current = chars[cursor]
            if stopAtBrace, current == "}" {
                cursor += 1
                break
            }
            if current == "{" {
                cursor += 1
                let inner = convertSpoken(chars, cursor: &cursor, stopAtBrace: true)
                result.append(inner)
                continue
            }
            if current == "}" {
                cursor += 1
                continue
            }
            if current == "^" {
                cursor += 1
                let argument = readNextArgument(chars, cursor: &cursor)
                if argument == "°" {
                    result.append("°")
                } else {
                    result.append("^")
                    result.append(argument)
                }
                continue
            }
            if current == "_" {
                cursor += 1
                let argument = readNextArgument(chars, cursor: &cursor)
                if !result.isEmpty, result.last != " " { result.append(" ") }
                result.append(argument)
                continue
            }
            if current == "~" {
                result.append(" ")
                cursor += 1
                continue
            }
            if current == "\\" {
                cursor += 1
                guard cursor < chars.count else { break }
                let first = chars[cursor]
                if !first.isASCIILetter {
                    cursor += 1
                    switch first {
                    case ",", ";", ":", "!", " ": result.append(" ")
                    case "\\": result.append(", ")
                    case "{", "}", "$", "%", "_", "#", "&": result.append(first)
                    default: result.append(first)
                    }
                    continue
                }
                var end = cursor
                while end < chars.count, chars[end].isASCIILetter { end += 1 }
                let command = String(chars[cursor..<end])
                cursor = end
                appendSpokenCommand(command, chars: chars, cursor: &cursor, to: &result)
                continue
            }
            result.append(current)
            cursor += 1
        }
        return result
    }

    private static func appendSpokenCommand(_ command: String, chars: [Character], cursor: inout Int, to result: inout String) {
        if command == "frac" || command == "dfrac" || command == "tfrac" {
            let numerator = readNextArgument(chars, cursor: &cursor)
            let denominator = readNextArgument(chars, cursor: &cursor)
            let top = needsGrouping(numerator) ? "(\(numerator))" : numerator
            let bottom = needsGrouping(denominator) ? "(\(denominator))" : denominator
            appendSpaceIfNeeded(&result)
            result.append("\(top) / \(bottom)")
            appendSpaceIfNeeded(&result)
            return
        }
        if command == "sqrt" {
            skipSpaces(chars, cursor: &cursor)
            var rootIndex: String?
            if cursor < chars.count, chars[cursor] == "[" {
                cursor += 1
                var end = cursor
                while end < chars.count, chars[end] != "]" { end += 1 }
                rootIndex = String(chars[cursor..<end]).trimmingCharacters(in: .whitespaces)
                cursor = min(end + 1, chars.count)
            }
            let radicand = readNextArgument(chars, cursor: &cursor)
            appendSpaceIfNeeded(&result)
            if let rootIndex, !rootIndex.isEmpty {
                result.append("\(rootIndex)√(\(radicand))")
            } else {
                result.append("√(\(radicand))")
            }
            return
        }
        if ignoredCommands.contains(command) {
            return
        }
        if unwrappedGroupCommands.contains(command) {
            let inner = readNextArgument(chars, cursor: &cursor)
            result.append(inner)
            return
        }
        if let symbol = spokenSymbols[command] {
            if symbol == "°" {
                result.append("°")
            } else {
                appendSpaceIfNeeded(&result)
                result.append(symbol)
                result.append(" ")
            }
            return
        }
        appendSpaceIfNeeded(&result)
        result.append(command)
        result.append(" ")
    }

    private static func readNextArgument(_ chars: [Character], cursor: inout Int) -> String {
        skipSpaces(chars, cursor: &cursor)
        guard cursor < chars.count else { return "" }
        if chars[cursor] == "{" {
            cursor += 1
            return convertSpoken(chars, cursor: &cursor, stopAtBrace: true).trimmingCharacters(in: .whitespaces)
        }
        if chars[cursor] == "\\" {
            cursor += 1
            guard cursor < chars.count else { return "" }
            var end = cursor
            while end < chars.count, chars[end].isASCIILetter { end += 1 }
            if end == cursor {
                let single = chars[cursor]
                cursor += 1
                return String(single)
            }
            let command = String(chars[cursor..<end])
            cursor = end
            if let symbol = spokenSymbols[command] { return symbol }
            return command
        }
        let char = chars[cursor]
        cursor += 1
        return String(char)
    }

    private static func skipSpaces(_ chars: [Character], cursor: inout Int) {
        while cursor < chars.count, chars[cursor].isWhitespace { cursor += 1 }
    }

    private static func needsGrouping(_ text: String) -> Bool {
        text.contains(" ") || text.contains("+") || text.contains("-") || text.contains("×") || text.contains("/")
    }

    private static func appendSpaceIfNeeded(_ result: inout String) {
        guard let last = result.last, !last.isWhitespace, last != "(", last != "[", last != "^" else { return }
        result.append(" ")
    }
}

extension Character {
    fileprivate var isWordLike: Bool { isLetter || isNumber }
    fileprivate var isASCIIDigit: Bool { unicodeScalars.count == 1 && (0x30...0x39).contains(unicodeScalars.first!.value) }
    fileprivate var isASCIILetter: Bool {
        guard unicodeScalars.count == 1 else { return false }
        let value = unicodeScalars.first!.value
        return (0x41...0x5A).contains(value) || (0x61...0x7A).contains(value)
    }
}
