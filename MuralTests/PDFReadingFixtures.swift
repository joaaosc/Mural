import AppKit
import PDFKit

/// Um item do sumário de um PDF de teste. `page` conta a partir de 1, como o `CGPDFContext` pede.
struct PDFFixtureOutline {
    var title: String
    var page: Int
    var children: [PDFFixtureOutline] = []
}

/// PDFs gerados dentro do teste, com texto de verdade (que a busca do PDFKit encontra) e sumário gravado no arquivo, como nos
/// documentos reais. O `PDFDocument.write(to:)` não grava sumário; por isso o contexto de PDF do CoreGraphics.
@MainActor
enum PDFReadingFixtures {
    enum FixtureError: Error {
        case context
        case document
    }

    /// Uma página por texto, em corpo 12; `outline` vazio dá um PDF sem sumário.
    static func document(pages: [String], outline: [PDFFixtureOutline] = []) throws -> PDFDocument {
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else { throw FixtureError.context }
        for text in pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(
                in: CGRect(x: 72, y: 72, width: 468, height: 648), withAttributes: [.font: NSFont.systemFont(ofSize: 12)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        if !outline.isEmpty {
            CGPDFContextSetOutline(context, [kCGPDFOutlineChildren: outline.map(dictionary)] as CFDictionary)
        }
        context.closePDF()
        guard let document = PDFDocument(data: data as Data) else { throw FixtureError.document }
        return document
    }

    /// Espera a condição ficar verdadeira (os avisos do PDFKit chegam no ator principal, que só os recebe quando o teste cede a vez).
    static func wait(timeout: Duration = .seconds(10), until condition: @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            if ContinuousClock.now > deadline { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    private static func dictionary(_ node: PDFFixtureOutline) -> [CFString: Any] {
        var result: [CFString: Any] = [kCGPDFOutlineTitle: node.title, kCGPDFOutlineDestination: node.page]
        if !node.children.isEmpty { result[kCGPDFOutlineChildren] = node.children.map(dictionary) }
        return result
    }
}
