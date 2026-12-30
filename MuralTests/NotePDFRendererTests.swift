import AppKit
import Foundation
import MuralKit
import PDFKit
import Testing

@testable import Mural

@Suite("Nota em PDF")
@MainActor
struct NotePDFRendererTests {
    private func tempURL(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
    }

    private func png(width: Int, height: Int) throws -> URL {
        let url = tempURL("png")
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            NSColor.red.setFill()
            rect.fill()
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let data = try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        try data.write(to: url)
        return url
    }

    private func document(
        _ item: BoardItem, imageURL: @escaping (String) -> URL? = { _ in nil }
    ) async throws -> PDFDocument {
        let url = tempURL("pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try await NotePDFRenderer.write(item, imageURL: imageURL, to: url)
        // Lido na memória: o arquivo some ao fim da função.
        return try #require(PDFDocument(data: try Data(contentsOf: url)))
    }

    @Test("texto longo ocupa mais de uma página e chega inteiro")
    func longTextPaginates() async throws {
        let body = (1...300).map { "Parágrafo número \($0) da nota." }.joined(separator: "\n\n")
        let pdf = try await document(BoardItem(kind: .text, title: "Ideias longas", text: body))
        #expect(pdf.pageCount > 1)
        let text = pdf.string ?? ""
        #expect(text.contains("Ideias longas"))
        #expect(text.contains("Parágrafo número 1 da nota."))
        #expect(text.contains("Parágrafo número 300 da nota."))
    }

    @Test("O PDF exporta apenas título e link do cartão de música e mantém URLs soltas intactas")
    func musicLine() async throws {
        let song = MusicSnapshot(kind: .song, catalogID: "1", title: "Faixa F01", subtitle: "Grupo G01")
        let item = noteWithCard(.music(song), text: "https://music.apple.com/br/album/disco-teste/4?i=5\n\n")
        let text = try await document(item).string ?? ""
        #expect(text.contains("Cartões"))
        #expect(text.contains("Faixa F01"))
        #expect(!text.contains("Grupo G01"))
        #expect(text.contains("https://music.apple.com/br/album/disco-teste/4?i=5"))
    }

    @Test("imagem mais alta que a página não trava e a nota termina")
    func hugeImageTerminates() async throws {
        let url = try png(width: 300, height: 6000)
        defer { try? FileManager.default.removeItem(at: url) }
        let item = BoardItem(kind: .text, title: "Foto", text: "Antes\n\n![Alta](alta.png)\n\nDepois")
        let pdf = try await document(item) { _ in url }
        #expect((1...4).contains(pdf.pageCount))
        #expect((pdf.string ?? "").contains("Depois"))
    }

    @Test("o anexo cabe na coluna e a fração é aplicada sem ampliar")
    func attachmentBounds() throws {
        let wide = try png(width: 2000, height: 100)
        let small = try png(width: 40, height: 40)
        defer {
            try? FileManager.default.removeItem(at: wide)
            try? FileManager.default.removeItem(at: small)
        }
        let area = NotesRichText.ImageArea(columnWidth: 400, maxHeight: 600)
        func bounds(_ block: NoteExport.Block, _ url: URL) -> CGRect? {
            let text = NotesRichText.attributedString(for: [block], imageArea: area) { _ in url }
            return (text.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)?.bounds
        }
        let half = try #require(bounds(.image(fileName: "a", alt: "", fraction: 0.5), wide))
        #expect(abs(half.width - 200) < 0.01)
        #expect(abs(half.height - 10) < 0.01)
        let full = try #require(bounds(.image(fileName: "a", alt: "", fraction: 1), wide))
        #expect(full.width <= 400)
        let notEnlarged = try #require(bounds(.image(fileName: "a", alt: "", fraction: 1), small))
        #expect(notEnlarged.width == 40)
        // Sem área (caminho do Notas), o anexo continua sem tamanho próprio.
        let untouched = NotesRichText.attributedString(for: [.image(fileName: "a", alt: "", fraction: 0.5)]) { _ in wide }
        #expect((untouched.attribute(.attachment, at: 0, effectiveRange: nil) as? NSTextAttachment)?.bounds == .zero)
    }

    @Test("nota vazia não grava arquivo")
    func emptyNote() async {
        let url = tempURL("pdf")
        await #expect(throws: NotePDFRenderer.Failure.empty) {
            try await NotePDFRenderer.write(
                BoardItem(kind: .text, title: "", text: " "), imageURL: { _ in nil }, to: url)
        }
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    private func noteWithCard(_ card: EmbeddedCard, text: String = "") -> BoardItem {
        let id = UUID()
        return BoardItem(
            kind: .text, title: "Cartões", text: text + NoteImageMarkup.cardLine(id: id, title: card.title),
            attachments: [NoteAttachment(fileName: NoteImageMarkup.cardAttachmentName(for: id), pixelWidth: 0, pixelHeight: 0, card: card)])
    }

    @Test("o endereço dos links aparece no papel: o da música e o de um link escrito na nota")
    func linkAddressesAreShown() async throws {
        let music = MusicSnapshot(
            kind: .song, catalogID: "1", url: URL(string: "https://music.apple.com/br/song/1"), title: "Faixa", subtitle: "Artista")
        let item = noteWithCard(.music(music), text: "Veja [o site](https://example.com/pagina) antes.\n\n")
        let text = try await document(item).string ?? ""
        #expect(text.contains("https://music.apple.com/br/song/1"))
        #expect(text.contains("o site (https://example.com/pagina)"))
    }

    @Test("link cujo texto já é o endereço não repete o endereço")
    func addressNotRepeated() async throws {
        let item = BoardItem(kind: .text, title: "T", text: "<https://example.com/a>")
        let text = try await document(item).string ?? ""
        #expect(text.components(separatedBy: "https://example.com/a").count == 2)
    }

    @Test("lembrete concluído e aberto saem diferentes")
    func reminderCheckbox() async throws {
        let done = ReminderSnapshot(identifier: "1", title: "Pão", isCompleted: true)
        let open = ReminderSnapshot(identifier: "1", title: "Pão")
        let doneText = try await document(noteWithCard(.reminder(done))).string ?? ""
        let openText = try await document(noteWithCard(.reminder(open))).string ?? ""
        #expect(doneText.contains("☑"))
        #expect(openText.contains("☐"))
        #expect(doneText != openText)
    }

    @Test("fórmulas LaTeX viram anexos vetoriais no texto formatado e no PDF; moeda e fórmula inválida ficam literais")
    func latexInRichTextAndPDF() async throws {
        let latexText = """
            Ângulo $\\varphi$ até $128^\\circ$:

            $$GM = KB + \\frac{I_T}{\\nabla} - KG = 1.18\\,\\mathrm{m}$$
            """
        let item = BoardItem(kind: .text, title: "Estabilidade", text: latexText)
        let blocks = NoteExport.blocks(for: item)
        let rich = NotesRichText.attributedString(for: blocks, imageArea: .init(columnWidth: 480, maxHeight: 700)) { _ in nil }
        var attachmentCount = 0
        rich.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rich.length)) { value, _, _ in
            if (value as? NSTextAttachment)?.image != nil { attachmentCount += 1 }
        }
        #expect(attachmentCount == 3)

        let pdf = try await document(item)
        #expect(pdf.pageCount >= 1)
        #expect((pdf.string ?? "").contains("Estabilidade"))

        // Moeda e fórmula inválida não viram anexo: preservam o texto original.
        let literal = NotesRichText.attributedString(
            for: [.paragraph("Custou R$ 5 e R$ 10, com $\\comandoInexistente{1}$.")]
        ) { _ in nil }
        var literalAttachments = 0
        literal.enumerateAttribute(.attachment, in: NSRange(location: 0, length: literal.length)) { value, _, _ in
            if value != nil { literalAttachments += 1 }
        }
        #expect(literalAttachments == 0)
        #expect(literal.string.contains("R$ 5 e R$ 10"))

        // O endereço escrito depois de um link que começa por uma fórmula é texto, não outra cópia dela.
        let link = NotesRichText.attributedString(for: [.paragraph("[$x$](https://example.com)")]) { _ in nil }
        let printed = NotePDFRenderer.showingLinkAddresses(in: link)
        #expect(printed.string == "\u{FFFC} (https://example.com)")
        #expect(printed.attribute(.attachment, at: 0, effectiveRange: nil) != nil)
        #expect(printed.attribute(.attachment, at: 3, effectiveRange: nil) == nil)
        #expect(literal.string.contains(#"$\comandoInexistente{1}$"#))
    }
}
