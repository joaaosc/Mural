import Foundation
import StretchText

/// Regras do Markdown das imagens coladas numa nota: a linha `![alt](arquivo)`, os nomes que a nota
/// cita e o marcador provisório que o editor troca quando o arquivo fica pronto.
public enum NoteImageMarkup {
    public static var defaultAlt: String {
        String(localized: "Imagem colada", bundle: #bundle, comment: "Texto alternativo padrão de uma imagem colada numa nota.")
    }

    private static let pendingScheme = "mural-colando:"
    private static let pendingAlt = "Colando imagem…"
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp",
    ]

    /// Linha de imagem Markdown para um arquivo de `Items/`.
    public static func line(fileName: String, alt: String = defaultAlt) -> String {
        "![\(alt)](\(fileName))"
    }

    /// Texto a inserir entre `preceding` e `following`: cada imagem num bloco próprio, separada do
    /// texto vizinho e das outras por uma linha em branco, sem linhas em branco sobrando nas pontas.
    public static func insertion(of lines: [String], after preceding: Substring, before following: Substring) -> String {
        guard !lines.isEmpty else { return "" }
        let before = isBlank(preceding) ? "" : String(repeating: "\n", count: max(0, 2 - trailingNewlines(in: preceding)))
        let after = isBlank(following) ? "" : String(repeating: "\n", count: max(0, 2 - leadingNewlines(in: following)))
        return before + lines.joined(separator: "\n\n") + after
    }

    /// Nomes de arquivo citados em linhas de imagem (as dentro de cerca de código não contam), só os
    /// que são de anexo, sem repetição e na ordem em que aparecem. Cartões embutidos não entram: não têm arquivo.
    public static func referencedFileNames(in text: String) -> [String] {
        references(in: text).fileNames
    }

    /// Os nomes de arquivo de imagem e os ids de cartões embutidos citados no texto, numa só passada de segmentação. Cada lista
    /// vem sem repetição e na ordem em que aparece; linhas dentro de cerca de código não contam.
    public static func references(in text: String) -> (fileNames: [String], cardIDs: [UUID]) {
        var seenNames = Set<String>()
        var seenIDs = Set<UUID>()
        var names: [String] = []
        var ids: [UUID] = []
        for segment in TextSegmenter.segment(text).segments where segment.kind == .image {
            guard let image = MarkdownImage.parse(segment.text) else { continue }
            if isAttachmentName(image.source) {
                if seenNames.insert(image.source).inserted { names.append(image.source) }
            } else if let id = cardID(inSource: image.source), seenIDs.insert(id).inserted {
                ids.append(id)
            }
        }
        return (names, ids)
    }

    /// Verdadeiro para exatamente `<UUID>.<extensão de imagem>`, o nome que o `ItemImporter` gera.
    public static func isAttachmentName(_ name: String) -> Bool {
        guard !name.contains("/"), !name.contains("..") else { return false }
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 36, UUID(uuidString: String(parts[0])) != nil else { return false }
        return imageExtensions.contains(parts[1].lowercased())
    }

    // MARK: Cartões embutidos

    /// Início da origem de uma linha de cartão embutido: `![título](mural-card:<UUID>)`.
    public static let cardScheme = "mural-card:"

    private static let cardExtension = "card"
    public static var cardFallbackTitle: String {
        String(
            localized: "Cartão", bundle: #bundle,
            comment: "Texto alternativo usado quando um cartão embutido numa nota não tem título. «cartão» é um item do mural.")
    }

    /// Linha de imagem Markdown para um cartão embutido. O título perde `]` e quebras de linha, que fechariam o texto alternativo
    /// ou partiriam a linha; sem nada sobrando, vira "Cartão".
    public static func cardLine(id: UUID, title: String) -> String {
        let cleaned =
            title
            .replacingOccurrences(of: "]", with: "")
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return "![\(cleaned.isEmpty ? cardFallbackTitle : cleaned)](\(cardScheme)\(id.uuidString))"
    }

    /// Verdadeiro para a origem de um cartão embutido (`mural-card:…`), já lida da linha de imagem.
    public static func isCardSource(_ source: String) -> Bool {
        source.hasPrefix(cardScheme)
    }

    /// O id de uma origem `mural-card:<UUID>`; `nil` se a origem é de outro tipo ou o id é inválido.
    public static func cardID(inSource source: String) -> UUID? {
        guard isCardSource(source) else { return nil }
        return UUID(uuidString: String(source.dropFirst(cardScheme.count)))
    }

    /// Ids de cartões citados em linhas de imagem (as dentro de cerca de código não contam), sem repetição e na ordem em que
    /// aparecem.
    public static func referencedCardIDs(in text: String) -> [UUID] {
        references(in: text).cardIDs
    }

    /// O nome do anexo de um cartão embutido: `<UUID>.card`.
    public static func cardAttachmentName(for id: UUID) -> String {
        "\(id.uuidString).\(cardExtension)"
    }

    /// Verdadeiro para exatamente `<UUID>.card`.
    public static func isCardAttachmentName(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 2 && parts[0].count == 36 && UUID(uuidString: String(parts[0])) != nil && parts[1] == cardExtension
    }

    // MARK: Marcador provisório

    /// Linha que ocupa o lugar da imagem enquanto o arquivo é gravado.
    public static func pendingLine(token: UUID) -> String {
        "![\(pendingAlt)](\(pendingScheme)\(token.uuidString))"
    }

    /// Verdadeiro para a linha de um marcador provisório (de qualquer token).
    public static func isPendingLine(_ line: some StringProtocol) -> Bool {
        MarkdownImage.parse(line).map { isPendingSource($0.source) } == true
    }

    /// Verdadeiro para a origem de um marcador provisório (`mural-colando:…`), já lida da linha de imagem.
    public static func isPendingSource(_ source: String) -> Bool {
        source.hasPrefix(pendingScheme)
    }

    /// Troca a linha do marcador por `replacement`; vazio tira a linha sem deixar duas linhas em branco seguidas.
    /// - Returns: `nil` se o marcador não está no texto.
    public static func replacingPending(_ token: UUID, with replacement: String, in text: String) -> String? {
        let marker = pendingLine(token: token)
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let index = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == marker }) else {
            guard text.contains(marker) else { return nil }
            return text.replacingOccurrences(of: marker, with: replacement)
        }
        if !replacement.isEmpty {
            lines[index] = replacement
            return lines.joined(separator: "\n")
        }
        lines.remove(at: index)
        if index == 0 {
            while lines.first.map(isBlank) == true { lines.removeFirst() }
        } else if index >= lines.count {
            while lines.last.map(isBlank) == true { lines.removeLast() }
        } else if isBlank(lines[index - 1]), isBlank(lines[index]) {
            lines.remove(at: index)
        }
        return lines.joined(separator: "\n")
    }

    /// Remove todos os marcadores provisórios (`mural-colando:…`) do texto, limpando linhas em branco extras ao redor.
    /// - Returns: `nil` se o texto não continha nenhum marcador provisório.
    public static func removingPendingLines(from text: String) -> String? {
        guard text.contains(pendingScheme) else { return nil }
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var changed = false
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if isPendingLine(line.trimmingCharacters(in: .whitespaces)) {
                lines.remove(at: index)
                changed = true
                if index == 0 {
                    while lines.first.map(isBlank) == true { lines.removeFirst() }
                } else if index >= lines.count {
                    while lines.last.map(isBlank) == true { lines.removeLast() }
                } else if isBlank(lines[index - 1]), isBlank(lines[index]) {
                    lines.remove(at: index)
                }
            } else if line.contains(pendingScheme) {
                let cleaned = line.replacing(/!\[[^\]]*\]\(mural-colando:[0-9A-Fa-f-]+\)/, with: "")
                if cleaned != line {
                    lines[index] = cleaned
                    changed = true
                }
                index += 1
            } else {
                index += 1
            }
        }
        return changed ? lines.joined(separator: "\n") : nil
    }

    // MARK: Tamanho da imagem

    /// Faixa e passo da largura da imagem, em porcentagem da coluna. 100 % é o padrão e não é gravado.
    public static let sizeRange = 20...100
    public static let sizeStep = 5

    /// A fração de largura (0,2…1) escrita no título `NN%` de uma imagem; `nil` se o título não tem esse formato.
    /// Valores fora da faixa são presos a ela e ajustados ao passo.
    public static func sizeFraction(fromTitle title: String?) -> Double? {
        guard let title, title.hasSuffix("%"), let value = Int(title.dropLast()) else { return nil }
        return Double(clampedPercent(value)) / 100
    }

    /// A fração de largura de uma imagem lida do texto: sem título válido, vale a coluna inteira.
    public static func sizeFraction(of image: MarkdownImage) -> Double {
        sizeFraction(fromTitle: image.title) ?? 1
    }

    /// Prende `percent` à faixa e ao passo.
    public static func clampedPercent(_ percent: Int) -> Int {
        // O número vem do texto da nota (`"9223372036854775807%"`): preso à faixa antes da conta, senão o `* sizeStep` estoura.
        let bounded = min(max(percent, sizeRange.lowerBound), sizeRange.upperBound)
        let stepped = Int((Double(bounded) / Double(sizeStep)).rounded()) * sizeStep
        return min(max(stepped, sizeRange.lowerBound), sizeRange.upperBound)
    }

    /// Reescreve o texto pondo `percent` no título de toda linha de imagem com a origem `source`; 100 % tira o título.
    /// Só linhas que são exatamente uma imagem (e fora de cerca de código) são tocadas; o resto do texto fica byte a byte igual.
    /// - Returns: `nil` se nenhuma linha muda (imagem ausente ou já nesse tamanho).
    /// shortcut: a mesma imagem citada duas vezes muda junto; os nomes vêm de UUID, então é raro. Separar se um dia houver reuso.
    public static func resizing(source: String, toPercent percent: Int, in text: String) -> String? {
        guard !isCardSource(source), !isPendingSource(source) else { return nil }
        let percent = clampedPercent(percent)
        let segmentation = TextSegmenter.segment(text)
        var result = ""
        var changed = false
        for segment in segmentation.segments {
            var piece = segment.text
            if segment.kind == .image, let image = MarkdownImage.parse(piece), image.source == source {
                let rewritten = rewrite(piece, image: image, percent: percent)
                if rewritten != piece {
                    piece = rewritten
                    changed = true
                }
            }
            result += piece
        }
        return changed ? result : nil
    }

    // MARK: Interno

    /// A linha de imagem com só o trecho do título trocado: recuo, alt, endereço (com ou sem `<…>`) e o fim da linha ficam como
    /// estavam, e a linha volta intacta quando nada muda. Um título que não é de tamanho só é substituído quando há um tamanho
    /// a gravar. Título com outras aspas (`'x'`, `(x)`) cai na reescrita completa, que o normaliza.
    private static func rewrite(_ line: String, image: MarkdownImage, percent: Int) -> String {
        let isSizeTitle = sizeFraction(fromTitle: image.title) != nil
        let newTitle: String? = percent == sizeRange.upperBound ? (isSizeTitle ? nil : image.title) : "\(percent)%"
        if newTitle == image.title { return line }
        let trailing = String(line.reversed().prefix { $0.isWhitespace }.reversed())
        let body = line.dropLast(trailing.count)
        let suffix = image.title.map { " \"\($0)\")" }
        if body.hasSuffix(")"), suffix == nil || body.hasSuffix(suffix!) {
            let head = body.dropLast(suffix?.count ?? 1)
            return head + (newTitle.map { " \"\($0)\")" } ?? ")") + trailing
        }
        let indent = String(line.prefix { $0 == " " })
        let destination = image.source.contains(where: \.isWhitespace) ? "<\(image.source)>" : image.source
        return "\(indent)![\(image.alt)](\(destination)\(newTitle.map { " \"\($0)\"" } ?? ""))\(trailing)"
    }

    private static func isBlank(_ text: some StringProtocol) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    private static func trailingNewlines(in text: Substring) -> Int {
        text.reversed().prefix { $0.isNewline || $0 == " " || $0 == "\t" }.filter(\.isNewline).count
    }

    private static func leadingNewlines(in text: Substring) -> Int {
        text.prefix { $0.isNewline || $0 == " " || $0 == "\t" }.filter(\.isNewline).count
    }
}
