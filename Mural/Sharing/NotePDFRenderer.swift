import AppKit
import Foundation
import MuralKit

/// Grava uma nota como PDF paginado, com o mesmo texto formatado que vai ao Notas. TextKit 1 (um contêiner por página) desenhando
/// direto num contexto de PDF: não usa `NSPrintOperation`, que dependeria da permissão de impressão da sandbox.
@MainActor
enum NotePDFRenderer {
    enum Failure: Error, Equatable {
        /// A nota não tem conteúdo exportável: nenhum arquivo é criado.
        case empty
        case cannotCreateFile
        /// A paginação parou antes do fim do texto: o arquivo incompleto não é entregue.
        case incomplete
    }

    private static let margin: CGFloat = 56.7  // ~2 cm
    private static let paragraphSpacing: CGFloat = 8

    /// Papel A4, ou Carta onde o sistema de medidas é o americano.
    static var pageSize: CGSize {
        Locale.current.measurementSystem == .us ? CGSize(width: 612, height: 792) : CGSize(width: 595.28, height: 841.89)
    }

    /// Ponto de entrada: grava `item` em `url`.
    static func write(
        _ item: BoardItem, model: BoardModel, to url: URL
    ) async throws {
        try await write(item, imageURL: { model.noteImageURL(named: $0) }, to: url)
    }

    static func write(
        _ item: BoardItem, imageURL: (String) -> URL?, to url: URL
    ) async throws {
        var blocks = NoteExport.blocks(for: item)
        // Título que o app tirou do texto já está na primeira linha da página: o bloco de título repetiria essa linha.
        if NoteMarkdownExport.hasDerivedTitle(item), case .title? = blocks.first { blocks.removeFirst() }
        let references = NoteMarkdownCards.MusicReferences(in: item)
        for index in blocks.indices where item.kind == .text {
            guard case .paragraph(let text) = blocks[index] else { continue }
            let urls = WebLink.urls(inText: text)
            guard urls.count == 1, let source = AppleMusicLink.snapshot(from: urls[0]),
                let url = source.url, ExternalURLPolicy.isAppleMusicWebLink(url)
            else { continue }
            let music = references.standalone(source)
            blocks[index] = .card(.music(music), title: music.title)
        }
        guard !blocks.isEmpty else { throw Failure.empty }
        let size = pageSize
        let content = CGSize(width: size.width - 2 * margin, height: size.height - 2 * margin)
        let text = NotesRichText.attributedString(
            for: blocks,
            // Uma linha de folga: a imagem mais a linha dela têm de caber no contêiner.
            imageArea: .init(columnWidth: content.width, maxHeight: content.height - 24),
            cardText: { card, title in
                let parts = NoteMarkdownCards.parts(for: references.resolve(card), title: title)
                // O lembrete leva a caixa de marcar na frente, como as tarefas; o resto não tem prefixo de caixa.
                let box = parts.prefix == "- [x] " ? "☑ " : parts.prefix == "- [ ] " ? "☐ " : ""
                return box + parts.text
            },
            imageURL: imageURL)
        try await render(prepared(showingLinkAddresses(in: text)), pageSize: size, to: url)
    }

    /// No papel o link não se clica: depois de cada trecho com link cujo texto visível não é o próprio endereço, vem ` (endereço)`.
    /// Vale para cartões e para `[texto](url)` escrito na nota. `mailto:` mostra só o e-mail.
    static func showingLinkAddresses(in text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        var insertions: [(location: Int, text: String, attributes: [NSAttributedString.Key: Any])] = []
        result.enumerateAttribute(.link, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            guard let url = (value as? URL) ?? (value as? String).flatMap({ URL(string: $0) }) else { return }
            let address = url.scheme == "mailto" ? String(url.absoluteString.dropFirst("mailto:".count)) : url.absoluteString
            let visible = result.attributedSubstring(from: range).string
            guard visible != address else { return }
            var attributes = result.attributes(at: range.location, effectiveRange: nil)
            attributes[.link] = nil
            insertions.append((NSMaxRange(range), " (\(address))", attributes))
        }
        for insertion in insertions.reversed() {
            result.insert(NSAttributedString(string: insertion.text, attributes: insertion.attributes), at: insertion.location)
        }
        return result
    }

    /// Cor preta fixa (a de rótulo sairia branca em aparência escura) e respiro entre os blocos, só no PDF.
    private static func prepared(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let whole = NSRange(location: 0, length: result.length)
        result.addAttribute(.foregroundColor, value: NSColor.black, range: whole)
        result.enumerateAttribute(.paragraphStyle, in: whole) { value, range, _ in
            let style = (value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
            style.paragraphSpacing = paragraphSpacing
            result.addAttribute(.paragraphStyle, value: style, range: range)
        }
        return result
    }

    // A paginação usa AppKit. Só suspende depois de restaurar o contexto gráfico da página.
    private static func render(_ text: NSAttributedString, pageSize: CGSize, to url: URL) async throws {
        try Task.checkCancellation()
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { throw Failure.cannotCreateFile }
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let contentSize = CGSize(width: pageSize.width - 2 * margin, height: pageSize.height - 2 * margin)
        var pages = 0
        var drawnGlyphs = 0
        while true {
            let container = NSTextContainer(size: contentSize)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let range = layout.glyphRange(for: container)
            // Guarda: um contêiner novo sem nenhum glifo (item que não cabe) pararia de avançar para sempre.
            if range.length == 0 { break }
            context.beginPDFPage(nil)
            context.saveGState()
            // O TextKit desenha com a origem no alto; o PDF tem a origem embaixo.
            context.translateBy(x: 0, y: pageSize.height)
            context.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            let origin = CGPoint(x: margin, y: margin)
            layout.drawBackground(forGlyphRange: range, at: origin)
            layout.drawGlyphs(forGlyphRange: range, at: origin)
            NSGraphicsContext.restoreGraphicsState()
            context.restoreGState()
            context.endPDFPage()
            pages += 1
            drawnGlyphs = NSMaxRange(range)
            if drawnGlyphs >= layout.numberOfGlyphs { break }
            await Task.yield()
            if Task.isCancelled {
                context.closePDF()
                await TemporaryExports.removeInBackground([url])
                throw CancellationError()
            }
        }
        context.closePDF()
        // Contêiner sem glifo com texto por vir (ou nenhuma página): o PDF sairia cortado, então não é entregue.
        guard pages > 0, drawnGlyphs >= layout.numberOfGlyphs else {
            await TemporaryExports.removeInBackground([url])
            throw Failure.incomplete
        }
    }
}
