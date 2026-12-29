import AppKit
import Foundation
import MuralEditorKit
import MuralKit

/// Monta o texto formatado (com as imagens coladas) para compartilhar ou exportar.
enum NotesRichText {
    private static let baseSize: CGFloat = 13
    private static let indentStep: CGFloat = 18

    /// Tamanho da área útil de uma página, usado só pelo PDF para dar tamanho às imagens.
    struct ImageArea {
        let columnWidth: CGFloat
        let maxHeight: CGFloat
    }

    /// `imageArea` e `cardText` são só do PDF: sem eles a saída é a usada no menu Compartilhar. `cardText` devolve o Markdown em linha de
    /// um cartão embutido (`nil` mantém a linha simples).
    static func attributedString(
        for blocks: [NoteExport.Block],
        imageArea: ImageArea? = nil,
        cardText: ((EmbeddedCard, String) -> String?)? = nil,
        imageURL: (String) -> URL?
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for block in blocks {
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(piece(for: block, imageArea: imageArea, cardText: cardText, imageURL: imageURL))
        }
        return result
    }

    private static func piece(
        for block: NoteExport.Block,
        imageArea: ImageArea?,
        cardText: ((EmbeddedCard, String) -> String?)?,
        imageURL: (String) -> URL?
    ) -> NSAttributedString {
        switch block {
        case .title(let text):
            return plain(text, font: .systemFont(ofSize: 22, weight: .bold))
        case .heading(let level, let text):
            let size: CGFloat = [1: 19, 2: 17, 3: 15][level] ?? baseSize
            if LaTeXMath.containsMath(in: text) {
                return inline(text, fontSize: size, bold: true, imageArea: imageArea)
            }
            return plain(text, font: .systemFont(ofSize: size, weight: .bold))
        case .paragraph(let text):
            return inline(text, imageArea: imageArea)
        case .listItem(let marker, let depth, let text):
            return listItem(marker: marker, depth: depth, text: text, imageArea: imageArea)
        case .quote(let text):
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = indentStep
            style.headIndent = indentStep
            return inline(text, italic: true, style: style, imageArea: imageArea)
        case .code(let text):
            return plain(text, font: .monospacedSystemFont(ofSize: baseSize, weight: .regular))
        case .image(let fileName, let alt, let fraction):
            if let url = imageURL(fileName), let image = NSImage(contentsOf: url) {
                let attachment = NSTextAttachment()
                attachment.image = image
                if let imageArea { attachment.bounds = bounds(of: image, fraction: fraction, in: imageArea) }
                return NSAttributedString(attachment: attachment)
            }
            return plain(alt, font: .systemFont(ofSize: baseSize))
        case .card(let card, let title):
            if let text = cardText?(card, title) { return inline(text) }
            return plain(cardLine(card, title: title), font: .systemFont(ofSize: baseSize))
        case .rule:
            return plain(String(repeating: "—", count: 20), font: .systemFont(ofSize: baseSize))
        }
    }

    /// Largura = coluna × fração, sem ampliar além do tamanho real; a altura acompanha a proporção e, se passar da página,
    /// os dois lados diminuem juntos (uma imagem mais alta que a página não pode travar a paginação).
    private static func bounds(of image: NSImage, fraction: Double, in area: ImageArea) -> CGRect {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return .zero }
        var width = min(area.columnWidth * fraction, size.width)
        var height = width * size.height / size.width
        if height > area.maxHeight {
            height = area.maxHeight
            width = height * size.width / size.height
        }
        return CGRect(x: 0, y: 0, width: width, height: height)
    }

    /// Linha de texto simples de um cartão embutido: música só o título (ou com URL oficial do Apple Music), lembrete/contato só o
    /// título, link "título (endereço)".
    private static func cardLine(_ card: EmbeddedCard, title: String) -> String {
        switch card {
        case .music(let snapshot):
            if let original = snapshot.url, let url = WebLink.removingCredentials(from: original),
                ExternalURLPolicy.isAppleMusicWebLink(url)
            {
                return "\(title) (\(WebLink.removingTrackingParameters(from: url).absoluteString))"
            }
            return title
        case .reminder, .contact:
            return title
        case .link(let info):
            return "\(title) (\(WebLink.removingTrackingParameters(from: info.url).absoluteString))"
        }
    }

    private static func listItem(
        marker: NoteExport.Marker, depth: Int, text: String, imageArea: ImageArea?
    ) -> NSAttributedString {
        let prefix: String =
            switch marker {
            case .bullet: "• "
            case .ordered(let number): "\(number). "
            case .task(let done): done ? "☑ " : "☐ "
            }
        let style = NSMutableParagraphStyle()
        let indent = CGFloat(depth) * indentStep
        style.firstLineHeadIndent = indent
        style.headIndent = indent + indentStep
        let result = NSMutableAttributedString(string: prefix, attributes: [.font: NSFont.systemFont(ofSize: baseSize)])
        result.append(inline(text, imageArea: imageArea))
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    private static func plain(_ text: String, font: NSFont) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font])
    }

    /// Interpreta a marcação em linha: negrito, itálico, código, link e fórmulas LaTeX (`$…$` / `$$…$$`).
    private static func inline(
        _ text: String,
        fontSize: CGFloat = baseSize,
        bold: Bool = false,
        italic: Bool = false,
        style: NSParagraphStyle? = nil,
        imageArea: ImageArea? = nil
    ) -> NSAttributedString {
        guard LaTeXMath.containsMath(in: text) else {
            return inlineMarkdown(text, fontSize: fontSize, bold: bold, italic: italic, style: style)
        }
        let result = NSMutableAttributedString()
        for segment in LaTeXMath.parse(text) {
            switch segment {
            case .text(let chunk):
                result.append(inlineMarkdown(chunk, fontSize: fontSize, bold: bold, italic: italic, style: style))
            case .math(let formula):
                result.append(mathAttachment(formula, fontSize: fontSize, style: style, imageArea: imageArea))
            }
        }
        return result
    }

    private static func mathAttachment(
        _ formula: LaTeXMath.Formula,
        fontSize: CGFloat,
        style: NSParagraphStyle?,
        imageArea: ImageArea?
    ) -> NSAttributedString {
        let mathSize = formula.mode == .display ? fontSize * 1.15 : fontSize
        guard let rendered = LaTeXMathRenderer.vectorImage(for: formula, fontSize: mathSize, textColor: .black) else {
            return plain(formula.raw, font: .systemFont(ofSize: fontSize))
        }
        var size = rendered.image.size
        var baseline = rendered.baselineFromBottom
        if let imageArea {
            if size.width > imageArea.columnWidth, size.width > 0 {
                let ratio = imageArea.columnWidth / size.width
                size = CGSize(width: imageArea.columnWidth, height: size.height * ratio)
                baseline *= ratio
            }
            if size.height > imageArea.maxHeight, size.height > 0 {
                let ratio = imageArea.maxHeight / size.height
                size = CGSize(width: size.width * ratio, height: imageArea.maxHeight)
                baseline *= ratio
            }
        }
        let attachment = NSTextAttachment()
        attachment.image = rendered.image
        let offsetY = formula.mode == .display ? 0 : -baseline
        attachment.bounds = CGRect(x: 0, y: offsetY, width: size.width, height: size.height)
        let piece = NSMutableAttributedString(attachment: attachment)
        if formula.mode == .display {
            let centered = (style?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            centered.alignment = .center
            piece.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 0, length: piece.length))
        } else if let style {
            piece.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: piece.length))
        }
        return piece
    }

    private static func inlineMarkdown(
        _ text: String,
        fontSize: CGFloat,
        bold: Bool,
        italic: Bool,
        style: NSParagraphStyle?
    ) -> NSAttributedString {
        let base = NSFont.systemFont(ofSize: fontSize, weight: bold ? .bold : .regular)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let parsed = try? AttributedString(markdown: text, options: options) else {
            return plain(text, font: base)
        }
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            let intent = run.inlinePresentationIntent ?? []
            var font = base
            if intent.contains(.code) { font = .monospacedSystemFont(ofSize: fontSize, weight: .regular) }
            var traits: NSFontTraitMask = []
            if intent.contains(.stronglyEmphasized) || bold { traits.insert(.boldFontMask) }
            if intent.contains(.emphasized) || italic { traits.insert(.italicFontMask) }
            if !traits.isEmpty { font = NSFontManager.shared.convert(font, toHaveTrait: traits) }
            var attributes: [NSAttributedString.Key: Any] = [.font: font]
            if let link = run.link { attributes[.link] = link }
            if let style { attributes[.paragraphStyle] = style }
            result.append(NSAttributedString(string: String(parsed[run.range].characters), attributes: attributes))
        }
        return result
    }
}

/// Compartilha o texto formatado do cartão pelo menu do sistema. A instância se mantém viva
/// enquanto o compartilhamento está em andamento, porque o serviço não retém o delegado.
@MainActor
final class NotesSharing: NSObject, NSSharingServiceDelegate, NSSharingServicePickerDelegate {
    private weak var model: BoardModel?
    private var keepAlive: NotesSharing?

    func share(_ item: BoardItem, model: BoardModel, from view: NSView?) {
        let blocks = NoteExport.blocks(for: item)
        guard !blocks.isEmpty, let anchor = view ?? NSApp.keyWindow?.contentView else { return }
        self.model = model
        let content = NotesRichText.attributedString(for: blocks) { model.noteImageURL(named: $0) }
        keepAlive = self
        let picker = NSSharingServicePicker(items: [content])
        picker.delegate = self
        let rect = view == nil ? NSRect(x: anchor.bounds.midX, y: anchor.bounds.midY, width: 1, height: 1) : anchor.bounds
        picker.show(relativeTo: rect, of: anchor, preferredEdge: .minY)
    }

    // MARK: NSSharingServiceDelegate

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: any Error) {
        let nsError = error as NSError
        if !(nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError) {
            model?.lastError = String(localized: "Não foi possível compartilhar o cartão.")
        }
        keepAlive = nil
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        keepAlive = nil
    }

    // MARK: NSSharingServicePickerDelegate

    func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        delegateFor sharingService: NSSharingService
    ) -> (any NSSharingServiceDelegate)? {
        self
    }

    func sharingServicePicker(
        _ sharingServicePicker: NSSharingServicePicker,
        didChoose service: NSSharingService?
    ) {
        if service == nil { keepAlive = nil }
    }
}
