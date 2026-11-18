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
    }

    private static let margin: CGFloat = 56.7  // ~2 cm
    private static let paragraphSpacing: CGFloat = 8

    /// Papel A4, ou Carta onde o sistema de medidas é o americano.
    static var pageSize: CGSize {
        Locale.current.measurementSystem == .us ? CGSize(width: 612, height: 792) : CGSize(width: 595.28, height: 841.89)
    }

    /// Ponto de entrada: grava `item` em `url`. `completedMusic` são as músicas já completadas pelo catálogo (por snapshot original).
    static func write(
        _ item: BoardItem, model: BoardModel, completedMusic: [MusicSnapshot: MusicSnapshot], to url: URL
    ) throws {
        try write(item, imageURL: { model.noteImageURL(named: $0) }, completedMusic: completedMusic, to: url)
    }

    static func write(
        _ item: BoardItem, imageURL: (String) -> URL?, completedMusic: [MusicSnapshot: MusicSnapshot], to url: URL
    ) throws {
        var blocks = NoteExport.blocks(for: item)
        // Título que o app tirou do texto já está na primeira linha da página: o bloco de título repetiria essa linha.
        if NoteMarkdownExport.hasDerivedTitle(item), case .title? = blocks.first { blocks.removeFirst() }
        guard !blocks.isEmpty else { throw Failure.empty }
        let size = pageSize
        let content = CGSize(width: size.width - 2 * margin, height: size.height - 2 * margin)
        let text = NotesRichText.attributedString(
            for: blocks,
            // Uma linha de folga: a imagem mais a linha dela têm de caber no contêiner.
            imageArea: .init(columnWidth: content.width, maxHeight: content.height - 24),
            cardText: { card, title in
                var card = card
                if case .music(let music) = card, let done = completedMusic[music] { card = .music(done) }
                return NoteMarkdownCards.parts(for: card, title: title).text
            },
            imageURL: imageURL)
        try render(prepared(text), pageSize: size, to: url)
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

    // shortcut: paginação na linha principal; tirar daqui se uma nota muito longa engasgar a janela
    private static func render(_ text: NSAttributedString, pageSize: CGSize, to url: URL) throws {
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { throw Failure.cannotCreateFile }
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let contentSize = CGSize(width: pageSize.width - 2 * margin, height: pageSize.height - 2 * margin)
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
            if NSMaxRange(range) >= layout.numberOfGlyphs { break }
        }
        context.closePDF()
    }
}
