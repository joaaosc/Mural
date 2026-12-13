import Foundation
import StretchText

/// Converte as referências internas em Markdown comum e preserva as quebras explícitas do texto da nota.
/// Puro: não toca em arquivos, na rede nem em AppKit; o app decide o texto de cada cartão e o caminho de cada imagem.
public enum NoteMarkdownExport {
    /// O texto exportado do cartão `item` (nota, post-it ou lista); vazio para os outros tipos. Termina com quebra de linha.
    /// - Parameters:
    ///   - cardLine: recebe o cartão embutido e o título dele e devolve a LINHA inteira de Markdown (sem quebra), ou `nil` para
    ///     "use só o título". O título vem sem escape: quem monta a linha escapa.
    ///   - imagePath: recebe o nome do anexo (`<UUID>.png`) e devolve o caminho a escrever (`imagens/<UUID>.png`), ou `nil` quando o
    ///     arquivo não vai junto (sobra o texto alternativo).
    ///   - musicLine: resolve um endereço avulso do Apple Music. Se devolver `nil`, a URL original fica intacta.
    ///   - inlineCardText: texto do cartão dentro de outro bloco, sem marcador de lista ou de citação.
    public static func markdown(
        for item: BoardItem, cardLine: (EmbeddedCard, String) -> String?, imagePath: (String) -> String?,
        musicLine: ((MusicSnapshot) -> String?)? = nil, inlineCardText: ((EmbeddedCard, String) -> String?)? = nil
    ) -> String {
        let result: String
        switch item.kind {
        case .text:
            let body = rewritten(
                item.text ?? "", in: item, cardLine: cardLine, imagePath: imagePath,
                musicLine: musicLine, inlineCardText: inlineCardText)
            result = heading(for: item, body: item.text ?? "") + metadata(for: item) + body
        case .sticky:
            result = metadata(for: item) + (item.text ?? "")
        case .checklist:
            result = checklist(item.checklistDocument, metadata: metadata(for: item))
        case .image, .video, .audio, .pdf, .book, .folder, .link, .reminder, .music, .contact, .fileReference, .appLink:
            return ""
        }
        let broken = withHardBreaks(result)
        guard let last = broken.last else { return "" }
        return last.isNewline ? broken : broken + "\n"
    }

    /// As músicas que a exportação pode mostrar: as dos cartões embutidos e as dos parágrafos que são só um endereço do Apple Music,
    /// na ordem do texto e sem repetição. O app completa as pobres (sem artista) antes de exportar.
    public static func musicSnapshots(in item: BoardItem) -> [MusicSnapshot] {
        guard item.kind == .text else { return [] }
        var found: [MusicSnapshot] = []
        var seen: Set<MusicSnapshot> = []
        for segment in TextSegmenter.segment(item.text ?? "").segments {
            if segment.kind == .paragraph, let music = musicLink(inParagraph: segment.text), seen.insert(music).inserted {
                found.append(music)
            }
            for (_, image) in references(in: segment) {
                guard let id = NoteImageMarkup.cardID(inSource: image.source),
                    case .music(let music)? = item.embeddedCard(id: id), seen.insert(music).inserted
                else { continue }
                found.append(music)
            }
        }
        return found
    }

    /// Uma colagem em andamento ou um cartão sem dados impede a exportação completa. O arquivo da foto é conferido no app.
    public static func hasUnresolvedAttachments(in item: BoardItem) -> Bool {
        guard item.kind == .text else { return false }
        for segment in TextSegmenter.segment(item.text ?? "").segments {
            for (_, image) in references(in: segment) {
                if NoteImageMarkup.isPendingSource(image.source) { return true }
                if NoteImageMarkup.isCardSource(image.source),
                    NoteImageMarkup.cardID(inSource: image.source).flatMap({ item.embeddedCard(id: $0) }) == nil
                {
                    return true
                }
            }
        }
        return false
    }

    /// Texto livre como texto simples de Markdown: espaços e quebras viram um espaço só e ganham `\` os sinais
    /// `` \ ` * _ [ ] < & ~ | ``, que virariam formatação, link ou tabela.
    public static func escaped(_ text: String) -> String {
        var result = ""
        for word in text.split(whereSeparator: \.isWhitespace) {
            if !result.isEmpty { result += " " }
            for character in word {
                if "\\`*_[]<&~|".contains(character) { result.append("\\") }
                result.append(character)
            }
        }
        return result
    }

    /// O endereço como destino de link: espaços, parênteses e sinais de menor e maior escapados, que fechariam o link no meio.
    public static func linkDestination(for url: URL) -> String {
        var result = ""
        for character in url.absoluteString {
            switch character {
            case " ": result += "%20"
            case "(": result += "%28"
            case ")": result += "%29"
            case "<": result += "%3C"
            case ">": result += "%3E"
            default: result.append(character)
            }
        }
        return result
    }

    // MARK: Quebras de linha

    /// No Mural cada linha do texto é uma linha na tela; no Markdown padrão uma quebra simples vira espaço. Dois espaços no fim da linha
    /// (menos a última do bloco) mantêm a quebra fora do Buvard. Só parágrafo, item de lista e citação; código, tabela, título e a linha
    /// de cartão (uma linha por bloco, com linha em branco em volta) ficam como estão.
    private static func withHardBreaks(_ markdown: String) -> String {
        let segments = TextSegmenter.segment(markdown).segments
        var result = ""
        for (index, segment) in segments.enumerated() {
            switch segment.kind {
            case .paragraph, .image:
                result += hardBreaks(in: segment.text, last: joinsImage(segments, after: index))
            case .listItem, .blockQuote:
                // shortcut: item ou citação que pode ter código dentro fica intacto, trocar se alguém misturar código e texto no mesmo item.
                let last = joinsImage(segments, after: index) && !absorbsNext(segments, after: index)
                result += mayHoldCode(segment.text) ? segment.text : hardBreaks(in: segment.text, last: last)
            case .blank:
                // A linha em branco que falta entre a citação ou a tabela e a linha colada (a mesma quebra, repetida).
                result += segment.text + (index > 0 && absorbsNext(segments, after: index - 1) ? segment.text : "")
            case .heading, .codeBlock, .table, .thematicBreak:
                result += segment.text
            }
        }
        return result
    }

    /// Tem cerca de código (``` ou ~~~) ou uma linha recuada em 4 colunas ou mais além do texto do item (código recuado, ou o que vem
    /// depois de uma linha em branco dentro do item): ali os dois espaços do fim da linha entrariam no código. A régua é a coluna onde
    /// começa o texto do item (`- ` = 2, `1. ` = 3, `10. ` = 4), não o marcador: continuação a 4 colunas de "10." é parágrafo.
    private static func mayHoldCode(_ text: String) -> Bool {
        if text.contains("```") || text.contains("~~~") { return true }
        var base = 0
        for (index, line) in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }).enumerated() {
            let indent = line.prefix { $0 == " " || $0 == "\t" }
            let columns = indent.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            if index == 0, let width = markerWidth(of: line.dropFirst(indent.count)) { base = columns + width }
            if index > 0 || base == 0, columns >= base + 4 { return true }
        }
        return false
    }

    /// Largura do marcador de lista (`-`, `*`, `+`, `1.`, `10)`) mais os espaços até o texto; `nil` fora disso, com tabulação depois do
    /// marcador ou com 5 espaços ou mais (o texto do item já é código recuado): quem chama fica com a régua conservadora.
    private static func markerWidth(of line: Substring) -> Int? {
        var width = 1
        if let first = line.first, !"-*+".contains(first) {
            let digits = line.prefix { $0.isASCII && $0.isNumber }
            guard (1...9).contains(digits.count), let mark = line.dropFirst(digits.count).first, mark == ")" || mark == "." else {
                return nil
            }
            width = digits.count + 1
        }
        let rest = line.dropFirst(width)
        if rest.isEmpty { return width + 1 }
        let spaces = rest.prefix { $0 == " " }.count
        return (1...4).contains(spaces) ? width + spaces : nil
    }

    /// O bloco `index` é citação ou tabela e o seguinte, em linha colada (uma quebra só entre eles), é do tipo que o CommonMark e o GFM
    /// puxam para dentro dela: a continuação preguiçosa. No Mural cada um é um bloco; a exportação põe a linha em branco entre eles.
    private static func absorbsNext(_ segments: [Segment], after index: Int) -> Bool {
        guard index + 2 < segments.count, ["\n", "\r\n", "\r"].contains(segments[index + 1].text) else { return false }
        let next = segments[index + 2]
        // Título setext (texto e sublinhado, duas linhas ou mais): na citação o sublinhado vira separador e o texto, continuação; na tabela,
        // o texto vira uma linha dela. O título `#` é de uma linha só e interrompe os dois, então não entra.
        let setext = next.kind == .heading && next.text.contains(where: \.isNewline)
        switch segments[index].kind {
        case .blockQuote:
            let indentedCode = next.kind == .codeBlock && (next.text.hasPrefix("    ") || next.text.hasPrefix("\t"))
            return indentedCode || setext || [.paragraph, .image, .table].contains(next.kind)
        // Outra tabela só chega colada quando o cabeçalho dela não começa com `|` (senão seria linha da primeira).
        case .table: return setext || [.paragraph, .image, .table].contains(next.kind)
        default: return false
        }
    }

    /// O bloco `index` e o seguinte estão em linhas coladas (uma quebra só entre eles) e uma delas é imagem: no Mural a imagem é um bloco
    /// próprio, mas no CommonMark ela ficaria na mesma linha do texto.
    private static func joinsImage(_ segments: [Segment], after index: Int) -> Bool {
        guard index + 2 < segments.count, ["\n", "\r\n", "\r"].contains(segments[index + 1].text) else { return false }
        let next = segments[index + 2].kind
        return next == .image || (segments[index].kind == .image && next == .paragraph)
    }

    /// `text` com a quebra explícita em cada linha menos a última; `last` pede também na última.
    private static func hardBreaks(in text: String, last: Bool) -> String {
        var result = ""
        var line = ""
        for character in text {
            if character == "\n" || character == "\r" || character == "\r\n" {
                result += hardBreak(line) + String(character)
                line = ""
            } else {
                line.append(character)
            }
        }
        return result + (last ? hardBreak(line) : line)
    }

    /// `line` com dois espaços no fim, menos quando já tem quebra explícita (dois espaços ou número ímpar de `\` no fim) ou só tem `>` e espaços
    /// (linha vazia de citação).
    private static func hardBreak(_ line: String) -> String {
        let spaces = line.reversed().prefix { $0 == " " }.count
        let slashes = line.reversed().prefix { $0 == "\\" }.count
        if spaces >= 2 || (spaces == 0 && slashes % 2 == 1) || line.allSatisfy({ $0 == ">" || $0.isWhitespace }) { return line }
        return line + "  "
    }

    // MARK: Título

    /// O título da nota é o que o app tirou do texto (`ContentClassifier.title(forText:)`) porque ninguém deu nome a ela: ele já está
    /// no corpo (ou é o recuo automático de uma nota só com imagem em qualquer dos idiomas do app), então a exportação não o repete.
    public static func hasDerivedTitle(_ item: BoardItem) -> Bool {
        guard item.kind == .text, !item.titleSetByUser else { return false }
        let body = item.text ?? ""
        if let derived = ContentClassifier.derivedTitle(forText: body) {
            return item.title == derived
        }
        return ContentClassifier.defaultNoteTitles.contains(item.title)
    }

    /// `# título` e a linha em branco, ou nada: sem título, com título derivado do texto, ou com a primeira linha do corpo já sendo ele
    /// (com ou sem `#`): "Plano" não esconde o título de um corpo que só começa com "Planos de viagem".
    private static func heading(for item: BoardItem, body: String) -> String {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !hasDerivedTitle(item) else { return "" }
        let firstLine = body.split(whereSeparator: \.isNewline).first { !$0.allSatisfy(\.isWhitespace) }
        if firstLine?.drop(while: { $0 == "#" || $0.isWhitespace }).trimmingCharacters(in: .whitespaces) == title { return "" }
        let line = "# \(headingText(title))\n"
        return body.allSatisfy(\.isWhitespace) ? line : line + "\n"
    }

    private static func headingText(_ title: String) -> String {
        // Uma sequência de # no fim de um título pode virar o fechamento do próprio título.
        let text = escaped(title)
        return text.hasSuffix("#") ? text.dropLast() + "\\#" : text
    }

    private static func metadata(for item: BoardItem) -> String {
        var result = ""
        let tags = item.tags.map(escaped).filter { !$0.isEmpty }
        if !tags.isEmpty {
            let label = String(localized: "Etiquetas", bundle: #bundle, comment: "Etiquetas do cartão exportado em Markdown.")
            result += "**\(label)** · \(tags.joined(separator: " · "))\n\n"
        }
        if let caption = item.caption, !isBlank(caption) {
            let label = String(localized: "Legenda", bundle: #bundle, comment: "Legenda do cartão exportado em Markdown.")
            result += "**\(label)** · \(escaped(caption))\n\n"
        }
        return result
    }

    // MARK: Lista de tarefas

    private static func checklist(_ document: ChecklistDocument, metadata: String) -> String {
        var blocks: [String] = []
        if !isBlank(document.title) { blocks.append("# \(headingText(document.title))") }
        if !metadata.isEmpty { blocks.append(metadata.trimmingCharacters(in: .newlines)) }
        if !isBlank(document.intro) { blocks.append(document.intro.trimmingCharacters(in: .newlines)) }
        for section in document.sections {
            if !isBlank(section.title) { blocks.append("## \(headingText(section.title))") }
            let tasks = section.entries.map { "- [\($0.isDone ? "x" : " ")] \(escaped($0.text))" }
            if !tasks.isEmpty { blocks.append(tasks.joined(separator: "\n")) }
        }
        return blocks.isEmpty ? "" : blocks.joined(separator: "\n\n") + "\n"
    }

    // MARK: Corpo da nota

    private static func rewritten(
        _ text: String, in item: BoardItem, cardLine: (EmbeddedCard, String) -> String?, imagePath: (String) -> String?,
        musicLine: ((MusicSnapshot) -> String?)?, inlineCardText: ((EmbeddedCard, String) -> String?)?
    ) -> String {
        var result = ""
        // Depois de tirar uma linha, as quebras que a seguiam saem junto, para não sobrar linha em branco a mais.
        var dropBlank = DropBlank.none
        for segment in TextSegmenter.segment(text).segments {
            var piece = segment.text
            switch segment.kind {
            case .image:
                if let image = MarkdownImage.parse(piece) {
                    let line = imageLine(image, in: item, cardLine: cardLine, imagePath: imagePath)
                    switch line {
                    case .unchanged: break
                    case .removed:
                        piece = ""
                        dropBlank = hadBlankLineBefore(result) ? .whole : .oneBreak
                    case .inline(let replacement):
                        piece = surrounding(piece, with: replacement)
                    case .block(let replacement):
                        piece = NoteImageMarkup.insertion(
                            of: [replacement], after: Substring(result), before: remainder(of: text, from: segment.utf8Range.upperBound))
                    }
                }
            case .paragraph, .listItem, .blockQuote, .table, .heading:
                if segment.kind == .paragraph, let music = musicLink(inParagraph: piece) {
                    let line = if let musicLine { musicLine(music) } else { cardLine(.music(music), music.title) }
                    if let line {
                        piece = NoteImageMarkup.insertion(
                            of: [line], after: Substring(result), before: remainder(of: text, from: segment.utf8Range.upperBound))
                    }
                } else {
                    piece = replacingInternalReferences(in: segment, item: item, inlineCardText: inlineCardText, imagePath: imagePath)
                }
            case .blank:
                switch dropBlank {
                case .none: break
                case .whole: piece = ""
                // Linha tirada sem linha em branco antes: a que vem depois separa dois parágrafos e fica, menos a quebra da própria linha.
                case .oneBreak: if let first = piece.first, first.isNewline { piece.removeFirst() }
                }
                dropBlank = .none
            case .codeBlock, .thematicBreak:
                break
            }
            if segment.kind != .image, segment.kind != .blank { dropBlank = .none }
            result += piece
        }
        return result
    }

    private enum DropBlank {
        case none, whole, oneBreak
    }

    /// O texto já montado termina em linha em branco (ou está vazio).
    private static func hadBlankLineBefore(_ text: String) -> Bool {
        text.isEmpty || text.reversed().prefix { $0.isNewline || $0 == " " || $0 == "\t" }.filter(\.isNewline).count >= 2
    }

    private enum ImageLine {
        case unchanged
        case removed
        /// Troca dentro da própria linha (mantém recuo e espaços do fim).
        case inline(String)
        /// Bloco novo, separado dos vizinhos por linha em branco.
        case block(String)
    }

    private static func imageLine(
        _ image: MarkdownImage, in item: BoardItem, cardLine: (EmbeddedCard, String) -> String?, imagePath: (String) -> String?
    ) -> ImageLine {
        if NoteImageMarkup.isPendingSource(image.source) { return .removed }
        if NoteImageMarkup.isCardSource(image.source) {
            let id = NoteImageMarkup.cardID(inSource: image.source)
            guard let id, let card = item.embeddedCard(id: id) else {
                return .block(escapingLeadingMarker(of: image.alt.isEmpty ? NoteImageMarkup.cardFallbackTitle : escaped(image.alt)))
            }
            let title = isBlank(card.title) ? (isBlank(image.alt) ? NoteImageMarkup.cardFallbackTitle : image.alt) : card.title
            return .block(cardLine(card, title) ?? escapingLeadingMarker(of: escaped(title)))
        }
        if NoteImageMarkup.isAttachmentName(image.source) {
            let alt = escaped(image.alt)
            let title = NoteImageMarkup.sizeFraction(fromTitle: image.title) == nil ? image.title : nil
            if let path = imagePath(image.source) {
                let suffix = title.map { " \"\($0)\"" } ?? ""
                return .inline("![\(alt)](\(destination(path))\(suffix))")
            }
            let caption = title.map(escaped).flatMap { $0.isEmpty || $0 == alt ? nil : $0 }
            let fallback = alt.isEmpty ? NoteImageMarkup.defaultAlt : alt
            return .inline(escapingLeadingMarker(of: fallback) + (caption.map { " — \($0)" } ?? ""))
        }
        return .unchanged
    }

    /// O caminho é um nome de arquivo real. `%`, `?` e `#` literais não indicam um escape, uma consulta ou um fragmento.
    private static func destination(_ path: String) -> String {
        var result = ""
        for scalar in path.unicodeScalars {
            if scalar.value < 0x21 || "%?#()<>\\|&\"".unicodeScalars.contains(scalar) {
                result += String(format: "%%%02X", scalar.value)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// `replacement` no lugar do miolo de `line`, mantendo o recuo e os espaços do fim.
    private static func surrounding(_ line: String, with replacement: String) -> String {
        let indent = line.prefix { $0 == " " }
        let trailing = line.reversed().prefix { $0.isWhitespace }.reversed()
        return String(indent) + replacement + String(trailing)
    }

    /// O texto de `text` a partir do byte `offset` (UTF-8), para a linha em branco depois do bloco ser garantida.
    private static func remainder(of text: String, from offset: Int) -> Substring {
        let utf8 = text.utf8
        guard let index = utf8.index(utf8.startIndex, offsetBy: offset, limitedBy: utf8.endIndex) else { return "" }
        return text[index...]
    }

    /// Um parágrafo que é só um endereço do Apple Music: a música que ele nomeia, para o app tentar completá-la.
    private static func musicLink(inParagraph text: String) -> MusicSnapshot? {
        let urls = WebLink.urls(inText: text)
        guard urls.count == 1 else { return nil }
        return AppleMusicLink.snapshot(from: urls[0])
    }

    /// Título de cartão que não existe mais, como parágrafo: o primeiro marcador (`#`, `>`, `-`, `+`, `1.`, `1)`) perde o efeito.
    public static func escapingLeadingMarker(of text: String) -> String {
        guard let first = text.first else { return text }
        if "#>-+=".contains(first) { return "\\" + text }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        if !digits.isEmpty, let mark = text.dropFirst(digits.count).first, mark == "." || mark == ")" {
            return digits + "\\" + text.dropFirst(digits.count)
        }
        return text
    }

    /// A validação, a consulta de músicas e a conversão reconhecem as mesmas referências fora de código.
    private static func references(in segment: Segment) -> [(Range<String.Index>, MarkdownImage)] {
        let text = segment.text
        guard segment.kind != .codeBlock, text.contains("![") else { return [] }
        if segment.kind == .image, let image = MarkdownImage.parse(text) {
            return [(text.startIndex..<text.endIndex, image)]
        }
        // Consome também escapes e delimitadores para não interpretar exemplos literais como anexos.
        let tokens = text.matches(of: /\\[\\!`]|`+|~{3,}|!\[[^\]\r\n]*\]\([ \t]*(?:<[^>\r\n]+>|[^()\s]+)(?:[ \t]+"[^"\r\n]*")?[ \t]*\)/)
        var result: [(Range<String.Index>, MarkdownImage)] = []
        var code: Substring?
        for (index, token) in tokens.enumerated() {
            let value = token.output
            if let delimiter = code {
                if value == delimiter { code = nil }
                continue
            }
            if value.first == "`" || value.first == "~" {
                let nestedFence = (segment.kind == .blockQuote || segment.kind == .listItem) && value.count >= 3
                if nestedFence || (value.first == "`" && tokens[(index + 1)...].contains(where: { $0.output == value })) {
                    code = value
                }
                continue
            }
            guard value.first == "!", let image = MarkdownImage.parse(value) else { continue }
            result.append((token.range, image))
        }
        return result
    }

    private static func replacingInternalReferences(
        in segment: Segment, item: BoardItem, inlineCardText: ((EmbeddedCard, String) -> String?)?,
        imagePath: (String) -> String?
    ) -> String {
        let text = segment.text
        var cursor = text.startIndex
        var result = ""
        for (range, image) in references(in: segment) {
            let line = imageLine(image, in: item, cardLine: { inlineCardText?($0, $1) }, imagePath: imagePath)
            result += text[cursor..<range.lowerBound]
            switch line {
            case .unchanged: result += text[range]
            case .removed: break
            case .inline(let replacement), .block(let replacement): result += replacement
            }
            cursor = range.upperBound
        }
        return cursor == text.startIndex ? text : result + text[cursor...]
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
