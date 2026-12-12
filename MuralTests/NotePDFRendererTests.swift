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
        _ item: BoardItem, imageURL: @escaping (String) -> URL? = { _ in nil },
        completed: [MusicSnapshot: MusicSnapshot] = [:]
    ) async throws -> PDFDocument {
        let url = tempURL("pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try await NotePDFRenderer.write(item, imageURL: imageURL, completedMusic: completed, to: url)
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

    @Test("a linha da música sai com o artista completado pelo catálogo")
    func musicLine() async throws {
        let id = UUID()
        let poor = MusicSnapshot(kind: .song, catalogID: "1", title: "Bohemian Rhapsody")
        let full = MusicSnapshot(kind: .song, catalogID: "1", title: "Bohemian Rhapsody", subtitle: "Queen")
        let item = BoardItem(
            kind: .text, title: "Playlist", text: NoteImageMarkup.cardLine(id: id, title: "Bohemian Rhapsody"),
            attachments: [
                NoteAttachment(
                    fileName: NoteImageMarkup.cardAttachmentName(for: id), pixelWidth: 0, pixelHeight: 0, card: .music(poor))
            ])
        let text = try await document(item, completed: [poor: full]).string ?? ""
        #expect(text.contains("Playlist"))
        #expect(text.contains("Bohemian Rhapsody"))
        #expect(text.contains("Queen"))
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
                BoardItem(kind: .text, title: "", text: " "), imageURL: { _ in nil }, completedMusic: [:], to: url)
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
}
