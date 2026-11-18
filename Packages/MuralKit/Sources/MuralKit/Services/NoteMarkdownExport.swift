import Foundation
import StretchText

/// Texto de uma nota como Markdown puro, sem nada interno do Mural. A regra: o texto da nota sai byte a byte igual, e só mudam as
/// linhas internas (cartão embutido `mural-card:`, imagem da nota com `"NN%"`, marcador provisório `mural-colando:`).
/// Puro: não toca em arquivos, na rede nem em AppKit; o app decide o texto de cada cartão e o caminho de cada imagem.
public enum NoteMarkdownExport {
    /// O texto exportado do cartão `item` (nota, post-it ou lista); vazio para os outros tipos. Termina com quebra de linha.
    /// - Parameters:
    ///   - cardLine: recebe o cartão embutido e o título dele e devolve a LINHA inteira de Markdown (sem quebra), ou `nil` para
    ///     "use só o título". O título vem sem escape: quem monta a linha escapa.
    ///   - imagePath: recebe o nome do anexo (`<UUID>.png`) e devolve o caminho a escrever (`imagens/<UUID>.png`), ou `nil` quando o
    ///     arquivo não vai junto (sobra o texto alternativo).
    public static func markdown(
        for item: BoardItem, cardLine: (EmbeddedCard, String) -> String?, imagePath: (String) -> String?
    ) -> String {
        let result: String
        switch item.kind {
        case .text:
            let body = rewritten(item.text ?? "", in: item, cardLine: cardLine, imagePath: imagePath)
            result = heading(for: item, body: item.text ?? "") + body
        case .sticky:
            result = item.text ?? ""
        case .checklist:
            result = checklist(item.checklistDocument)
        case .image, .video, .audio, .pdf, .book, .folder, .link, .reminder, .music, .contact, .fileReference, .appLink:
            return ""
        }
        guard let last = result.last else { return "" }
        return last.isNewline ? result : result + "\n"
    }

    /// As músicas que a exportação pode mostrar: as dos cartões embutidos e as dos parágrafos que são só um endereço do Apple Music,
    /// na ordem do texto e sem repetição. O app completa as pobres (sem artista) antes de exportar.
    public static func musicSnapshots(in item: BoardItem) -> [MusicSnapshot] {
        guard item.kind == .text else { return [] }
        var found: [MusicSnapshot] = []
        for segment in TextSegmenter.segment(item.text ?? "").segments {
            var candidate: MusicSnapshot?
            if segment.kind == .image, let image = MarkdownImage.parse(segment.text),
                let id = NoteImageMarkup.cardID(inSource: image.source), case .music(let music)? = item.embeddedCard(id: id)
            {
                candidate = music
            } else if segment.kind == .paragraph {
                candidate = musicLink(inParagraph: segment.text)
            }
            if let candidate, !found.contains(candidate) { found.append(candidate) }
        }
        return found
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

    // MARK: Título

    /// `# título` e a linha em branco, ou nada: sem título, ou com o corpo já começando por esse mesmo título.
    private static func heading(for item: BoardItem, body: String) -> String {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return "" }
        if ItemImporter.leadingHeading(of: body)?.title == item.title || body.hasPrefix(item.title) { return "" }
        let line = "# \(escaped(title))\n"
        return body.allSatisfy(\.isWhitespace) ? line : line + "\n"
    }

    // MARK: Lista de tarefas

    private static func checklist(_ document: ChecklistDocument) -> String {
        var blocks: [String] = []
        if !isBlank(document.title) { blocks.append("# \(escaped(document.title))") }
        if !isBlank(document.intro) { blocks.append(document.intro.trimmingCharacters(in: .newlines)) }
        for section in document.sections {
            if !isBlank(section.title) { blocks.append("## \(escaped(section.title))") }
            let tasks = section.entries.map { "- [\($0.isDone ? "x" : " ")] \(escaped($0.text))" }
            if !tasks.isEmpty { blocks.append(tasks.joined(separator: "\n")) }
        }
        return blocks.isEmpty ? "" : blocks.joined(separator: "\n\n") + "\n"
    }

    // MARK: Corpo da nota

    private static func rewritten(
        _ text: String, in item: BoardItem, cardLine: (EmbeddedCard, String) -> String?, imagePath: (String) -> String?
    ) -> String {
        var result = ""
        // Depois de tirar uma linha, as quebras que a seguiam saem junto, para não sobrar linha em branco a mais.
        var dropNextBlank = false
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
                        dropNextBlank = true
                    case .inline(let replacement):
                        piece = surrounding(piece, with: replacement)
                    case .block(let replacement):
                        piece = NoteImageMarkup.insertion(
                            of: [replacement], after: Substring(result), before: remainder(of: text, from: segment.utf8Range.upperBound))
                    }
                }
            case .paragraph:
                if let music = musicLink(inParagraph: piece), let line = cardLine(.music(music), music.title) {
                    piece = NoteImageMarkup.insertion(
                        of: [line], after: Substring(result), before: remainder(of: text, from: segment.utf8Range.upperBound))
                }
            case .listItem, .blockQuote, .table:
                piece = replacingCardReferences(in: piece, item: item)
            case .blank:
                if dropNextBlank { piece = "" }
                dropNextBlank = false
            case .heading, .codeBlock, .thematicBreak:
                break
            }
            if segment.kind != .image, segment.kind != .blank { dropNextBlank = false }
            result += piece
        }
        return result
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
                return .block(escapingLeadingMarker(of: image.alt.isEmpty ? "Cartão" : escaped(image.alt)))
            }
            let title = card.title.isEmpty ? image.alt : card.title
            return .block(cardLine(card, title) ?? escapingLeadingMarker(of: escaped(title)))
        }
        if NoteImageMarkup.isAttachmentName(image.source) {
            if let path = imagePath(image.source) {
                return .inline("![\(image.alt)](\(destination(path)))")
            }
            return .inline(image.alt)
        }
        return .unchanged
    }

    /// Endereço de arquivo local como destino: só o que fecharia o link (espaço e parênteses) é escapado.
    private static func destination(_ path: String) -> String {
        path.replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: "(", with: "%28")
            .replacingOccurrences(of: ")", with: "%29")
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
    private static func escapingLeadingMarker(of text: String) -> String {
        guard let first = text.first else { return text }
        if "#>-+=".contains(first) { return "\\" + text }
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        if !digits.isEmpty, let mark = text.dropFirst(digits.count).first, mark == "." || mark == ")" {
            return digits + "\\" + text.dropFirst(digits.count)
        }
        return text
    }

    // shortcut: referência interna dentro de lista, citação ou tabela vira só o título (a página de leitura também mostra só ele);
    // imagem de anexo ali dentro fica como está. Trocar se um dia a lista passar a levar imagem.

    private static func replacingCardReferences(in text: String, item: BoardItem) -> String {
        guard text.contains(NoteImageMarkup.cardScheme) else { return text }
        return text.replacing(/!\[([^\]\n]*)\]\(mural-card:([0-9A-Fa-f-]{36})\)/) { match in
            let card = UUID(uuidString: String(match.output.2)).flatMap { item.embeddedCard(id: $0) }
            return escaped(card?.title ?? String(match.output.1))
        }
    }

    private static func isBlank(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
