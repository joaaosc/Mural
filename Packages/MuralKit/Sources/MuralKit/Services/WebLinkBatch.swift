import Foundation

/// Extrai e deduplica um lote de endereços da web (`http`, `https` ou `www.`) de um texto colado ou digitado
/// na folha "Adicionar links…".
///
/// Diferente de `WebLink.urls(inText:)` (usado pelo ⌘V global, que exige que toda linha seja só um link para não
/// engolir parágrafos), aqui a pessoa pediu explicitamente para inserir links: linhas com marcadores, texto de
/// apoio, vários links na mesma linha e links Markdown (`[Título](https://...)`) são aceitos com tolerância,
/// preservando a ordem da primeira ocorrência e descartando apenas o que não for endereço válido sem credenciais.
public enum WebLinkBatch {
    /// Teto de links distintos por lote (evita criar centenas de cartões de uma vez por engano).
    public static let maximumLinks = 200
    /// Teto de texto analisado de uma vez (~256 KiB), evitando travamentos ao colar documentos inteiros.
    public static let maximumInputBytes = 256_000

    /// Resultado da extração de um texto de entrada.
    public struct ParseResult: Equatable, Sendable {
        /// Links válidos e únicos, na ordem em que apareceram primeiro.
        public var drafts: [LinkDraft]
        /// Quantas ocorrências válidas repetiram uma página já incluída (mesma `WebLink.dedupeKey`).
        public var duplicateCount: Int
        /// Quantas linhas não vazias não produziram nenhum endereço da web válido.
        public var ignoredLineCount: Int
        /// Verdadeiro quando havia mais links distintos além do teto (`maximumLinks`).
        public var exceededLimit: Bool
        /// Verdadeiro quando o texto ultrapassou `maximumInputBytes` e foi cortado com segurança.
        public var inputTruncated: Bool

        public init(
            drafts: [LinkDraft] = [],
            duplicateCount: Int = 0,
            ignoredLineCount: Int = 0,
            exceededLimit: Bool = false,
            inputTruncated: Bool = false
        ) {
            self.drafts = drafts
            self.duplicateCount = duplicateCount
            self.ignoredLineCount = ignoredLineCount
            self.exceededLimit = exceededLimit
            self.inputTruncated = inputTruncated
        }
    }

    /// Extrai todos os endereços da web válidos de `text`, preservando títulos de links Markdown e aplicando
    /// metadados mais ricos de `enrichments` (por exemplo, títulos e resumos vindos do Safari).
    public static func parse(
        _ text: String,
        enrichments: [String: LinkDraft] = [:],
        limit: Int = maximumLinks,
        maximumBytes: Int = maximumInputBytes
    ) -> ParseResult {
        let clampedLimit = max(1, limit)
        let (boundedText, inputTruncated) = clampInput(text, to: maximumBytes)
        var drafts: [LinkDraft] = []
        var indexByKey: [String: Int] = [:]
        var duplicateCount = 0
        var ignoredLineCount = 0
        var exceededLimit = false

        func record(_ rawDraft: LinkDraft) {
            guard WebLink.isCredentialFreeWebAddress(rawDraft.url) else { return }
            let key = WebLink.dedupeKey(for: rawDraft.url)
            let mergedDraft = Self.enriched(rawDraft, with: enrichments[key])
            if let existingIndex = indexByKey[key] {
                duplicateCount += 1
                if Self.richness(of: mergedDraft) > Self.richness(of: drafts[existingIndex]) {
                    drafts[existingIndex] = mergedDraft
                }
                return
            }
            guard drafts.count < clampedLimit else {
                exceededLimit = true
                return
            }
            indexByKey[key] = drafts.count
            drafts.append(mergedDraft)
        }

        for rawLine in boundedText.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let extracted = extractFromLine(trimmed)
            if extracted.isEmpty {
                ignoredLineCount += 1
            } else {
                for draft in extracted {
                    record(draft)
                }
            }
        }

        return ParseResult(
            drafts: drafts,
            duplicateCount: duplicateCount,
            ignoredLineCount: ignoredLineCount,
            exceededLimit: exceededLimit,
            inputTruncated: inputTruncated
        )
    }

    /// Junta rascunhos novos (colados ou arrastados) ao texto já digitado, acrescentando só os endereços
    /// ainda ausentes (mesma `WebLink.dedupeKey`). Devolve o texto atualizado, os metadados enriquecidos e
    /// quantos links novos entraram ou já estavam presentes.
    ///
    /// Os que passam de `maximumLinks` entram no texto assim mesmo: quem o lê (`parse`) corta e avisa, como no texto digitado.
    public static func appending(
        _ incoming: [LinkDraft],
        to existingText: String,
        enrichments: [String: LinkDraft] = [:]
    ) -> (text: String, enrichments: [String: LinkDraft], addedCount: Int, alreadyPresentCount: Int) {
        let current = parse(existingText, enrichments: enrichments, limit: .max)
        var existingKeys = Set(current.drafts.map { WebLink.dedupeKey(for: $0.url) })
        var updatedEnrichments = enrichments
        var linesToAppend: [String] = []
        var alreadyPresentCount = 0

        for draft in incoming where WebLink.isCredentialFreeWebAddress(draft.url) {
            let key = WebLink.dedupeKey(for: draft.url)
            if let prior = updatedEnrichments[key] {
                if richness(of: draft) > richness(of: prior) {
                    updatedEnrichments[key] = draft
                }
            } else if richness(of: draft) > 0 {
                updatedEnrichments[key] = draft
            }

            if existingKeys.contains(key) {
                alreadyPresentCount += 1
                continue
            }
            existingKeys.insert(key)
            linesToAppend.append(draft.url.absoluteString)
        }

        guard !linesToAppend.isEmpty else {
            return (existingText, updatedEnrichments, 0, alreadyPresentCount)
        }

        let trimmedEnd = existingText.trimmingCharacters(in: .whitespacesAndNewlines)
        let appendedBlock = linesToAppend.joined(separator: "\n")
        let combined: String
        if trimmedEnd.isEmpty {
            combined = appendedBlock
        } else if existingText.hasSuffix("\n") {
            combined = existingText + appendedBlock
        } else {
            combined = existingText + "\n" + appendedBlock
        }
        return (combined, updatedEnrichments, linesToAppend.count, alreadyPresentCount)
    }

    /// Remove do texto todas as ocorrências de um link com a chave `dedupeKey`, mantendo os demais intactos.
    public static func removing(dedupeKey targetKey: String, from text: String) -> String {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        var keptLines: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                if !keptLines.isEmpty { keptLines.append(line) }
                continue
            }
            let extracted = extractFromLine(trimmed)
            let matchesTarget = extracted.contains { WebLink.dedupeKey(for: $0.url) == targetKey }
            guard matchesTarget else {
                keptLines.append(line)
                continue
            }
            let remaining = extracted.filter { WebLink.dedupeKey(for: $0.url) != targetKey }
            for draft in remaining {
                if let title = nonBlank(draft.title) {
                    keptLines.append("[\(title)](\(draft.url.absoluteString))")
                } else {
                    keptLines.append(draft.url.absoluteString)
                }
            }
        }

        return keptLines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    // MARK: Extração linear por linha

    private static func clampInput(_ text: String, to maximumBytes: Int) -> (String, Bool) {
        guard text.utf8.count > maximumBytes else { return (text, false) }
        var utf8End = text.utf8.index(text.startIndex, offsetBy: maximumBytes)
        var characterEnd = utf8End.samePosition(in: text)
        while characterEnd == nil, utf8End > text.utf8.startIndex {
            utf8End = text.utf8.index(before: utf8End)
            characterEnd = utf8End.samePosition(in: text)
        }
        // O corte recua até um espaço: um endereço pela metade abriria outra página.
        let slice = text[..<(characterEnd ?? text.startIndex)]
        return (String(slice[..<(slice.lastIndex(where: \.isWhitespace) ?? slice.startIndex)]), true)
    }

    /// Extrai links Markdown `[Título](url)` e URLs soltos (`https://`, `http://`, `www.`) de uma linha.
    private static func extractFromLine(_ line: String) -> [LinkDraft] {
        var drafts: [LinkDraft] = []
        var index = line.startIndex
        // O trecho em que um link Markdown já não fechou não é relido a cada `[`: numa linha de colchetes, a conta seria quadrática.
        var markdownStart = line.startIndex

        while index < line.endIndex {
            // 1. Link Markdown: [Título](https://...)
            if line[index] == "[", index >= markdownStart {
                let (markdownDraft, nextIndex) = parseMarkdownLink(in: line, from: index)
                if let markdownDraft {
                    drafts.append(markdownDraft)
                    index = nextIndex
                    continue
                }
                markdownStart = nextIndex
            }

            // 2. Endereço web solto começando em fronteira válida (início da linha ou após separador/invólucro).
            if isURLStartBoundary(in: line, at: index), hasWebPrefix(line[index...]) {
                let (bareURL, nextIndex) = scanBareURL(in: line, from: index)
                if let bareURL {
                    drafts.append(LinkDraft(url: bareURL))
                }
                index = nextIndex
                continue
            }

            index = line.index(after: index)
        }

        return drafts
    }

    /// Lê `[Título](destino)` respeitando parênteses balanceados na URL (ex.: artigos da Wikipedia).
    /// - Returns: o link e onde ele termina; sem link, até onde não adianta procurar outro.
    private static func parseMarkdownLink(in line: String, from start: String.Index) -> (LinkDraft?, String.Index) {
        let titleStart = line.index(after: start)
        // Um `[` antes do `]` começa outro link.
        guard let closeBracket = line[titleStart...].firstIndex(where: { $0 == "]" || $0 == "[" }) else { return (nil, line.endIndex) }
        guard line[closeBracket] == "]" else { return (nil, closeBracket) }
        let afterBracket = line.index(after: closeBracket)
        guard afterBracket < line.endIndex, line[afterBracket] == "(" else { return (nil, afterBracket) }

        func draft(endingAt end: String.Index) -> LinkDraft? {
            let rawDestination = String(line[line.index(after: afterBracket)..<end]).trimmingCharacters(in: .whitespaces)
            guard let url = WebLink.url(from: unwrapAngleBrackets(rawDestination)) else { return nil }
            return LinkDraft(url: url, title: nonBlank(String(line[titleStart..<closeBracket])))
        }

        var cursor = line.index(after: afterBracket)
        var depth = 1
        while cursor < line.endIndex {
            let ch = line[cursor]
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
                if depth == 0 {
                    let link = draft(endingAt: cursor)
                    return (link, link == nil ? cursor : line.index(after: cursor))
                }
            } else if ch.isWhitespace {
                // Markdown permite título opcional após espaço: [texto](url "título").
                guard let link = draft(endingAt: cursor) else { return (nil, cursor) }
                guard let closingParen = line[cursor...].firstIndex(of: ")") else { return (nil, line.endIndex) }
                return (link, line.index(after: closingParen))
            }
            cursor = line.index(after: cursor)
        }
        return (nil, line.endIndex)
    }

    private static func isURLStartBoundary(in line: String, at index: String.Index) -> Bool {
        guard index > line.startIndex else { return true }
        let previous = line[line.index(before: index)]
        return previous.isWhitespace || "<\"'([,;|•–—".contains(previous)
    }

    private static func scanBareURL(in line: String, from start: String.Index) -> (URL?, String.Index) {
        // O apóstrofo pode ser do endereço (`/O'Brien`): só fecha o que começou depois de outro, e não no meio de uma palavra.
        let isQuoted = start > line.startIndex && line[line.index(before: start)] == "'"
        var end = start
        while end < line.endIndex, !line[end].isWhitespace, !"<>\"".contains(line[end]) {
            let next = line.index(after: end)
            if isQuoted, line[end] == "'", next == line.endIndex || !(line[next].isLetter || line[next].isNumber) { break }
            end = next
        }

        // Sozinho na linha, o "!" do fim é do endereço (`?chave=1!`); no meio de uma frase, é da frase.
        let isAlone = start == line.startIndex && end == line.endIndex
        let cleaned = trimTrailingPunctuation(String(line[start..<end]), punctuation: isAlone ? ".,;:?" : ".,;:?!'")
        return (WebLink.url(from: cleaned), end)
    }

    private static func hasWebPrefix(_ slice: Substring) -> Bool {
        let lower = slice.prefix(8).lowercased()
        return lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("www.")
    }

    private static func unwrapAngleBrackets(_ value: String) -> String {
        if value.hasPrefix("<"), value.hasSuffix(">"), value.count >= 2 {
            return String(value.dropFirst().dropLast())
        }
        return value
    }

    /// Remove pontuação final que normalmente pertence à frase em volta do link, preservando parênteses
    /// e colchetes balanceados que fazem parte da própria URL.
    private static func trimTrailingPunctuation(_ token: String, punctuation: String) -> String {
        var result = token
        // Quantos fechamentos sobram de cada tipo, contados uma vez só.
        var unmatched: [Character: Int] = [:]
        for (open, close) in [("(", ")"), ("[", "]"), ("{", "}")] as [(Character, Character)] {
            unmatched[close] = token.count { $0 == close } - token.count { $0 == open }
        }
        while let last = result.last {
            if let count = unmatched[last] {
                guard count > 0 else { break }
                unmatched[last] = count - 1
            } else if !punctuation.contains(last) {
                break
            }
            result.removeLast()
        }
        return result
    }

    private static func enriched(_ draft: LinkDraft, with extra: LinkDraft?) -> LinkDraft {
        guard let extra else { return draft }
        return LinkDraft(
            url: draft.url,
            title: nonBlank(draft.title) ?? nonBlank(extra.title),
            summary: nonBlank(draft.summary) ?? nonBlank(extra.summary),
            imageURL: draft.imageURL ?? extra.imageURL
        )
    }

    private static func richness(of draft: LinkDraft) -> Int {
        let texts = [draft.title, draft.summary].count { nonBlank($0) != nil }
        return texts + (draft.imageURL == nil ? 0 : 1)
    }

    private static func nonBlank(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
