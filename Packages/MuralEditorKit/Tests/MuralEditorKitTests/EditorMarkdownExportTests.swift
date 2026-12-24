import CoreGraphics
import Foundation
import ImageIO
import MuralKit
import Testing
import UniformTypeIdentifiers

@testable import MuralEditorKit

struct EditorMarkdownExportTests {
    @Test("A prévia e o arquivo preservam os parágrafos, sem incluir credenciais do cartão")
    func markdown() async throws {
        let id = UUID()
        let url = try #require(URL(string: "https://alice:secret@example.org/page?utm_source=test"))
        let text = "# Título\n\nSegundo **parágrafo**.\n\n" + NoteImageMarkup.cardLine(id: id, title: "Link")
        let export = EditorMarkdownExport(
            contents: .init(text: text, embeds: [id: .link(LinkInfo(url: url))]), maxPixelWidth: nil)
        let data = try #require(try export.fileWrapper().regularFileContents)
        let output = String(decoding: data, as: UTF8.self)
        let preview = try await export.preview()
        #expect(output == preview)
        #expect(output.hasPrefix("# Título\n\nSegundo **parágrafo**.\n\n"))
        #expect(output.contains("https://example.org/page"))
        #expect(!output.contains("secret"))
        #expect(!output.contains("utm_source"))
        #expect(!output.contains("mural-card:"))
    }

    @Test("Referências musicais preservam apenas a faixa e o link oficial, sem artista legado, credenciais ou rastreamento")
    func musicReference() async throws {
        let id = UUID()
        let url = try #require(URL(string: "https://demo:sample@music.apple.com/br/album/1?i=2&utm_source=teste"))
        let song = MusicSnapshot(kind: .song, url: url, title: "Faixa 02", subtitle: "Grupo G01")
        let text = NoteImageMarkup.cardLine(id: id, title: song.title)
        let export = EditorMarkdownExport(contents: .init(text: text, embeds: [id: .music(song)]), maxPixelWidth: nil)
        let data = try #require(try export.fileWrapper().regularFileContents)
        let output = String(decoding: data, as: UTF8.self)
        #expect(try await export.preview() == output)
        #expect(output.contains("[Faixa 02](https://music.apple.com/br/album/1?i=2)"))
        #expect(!output.contains("Grupo G01") && !output.contains("sample") && !output.contains("utm_source"))
    }

    @Test("Redimensiona a cópia, mantém a proporção e só usa extensão reconhecida nos bytes")
    func images() throws {
        let id = UUID()
        let png = try makePNG()
        let source = NoteImagePaste.Source.data(png, fileExtension: "../../bad")
        let text = "Foto\n\n" + NoteImageMarkup.pendingLine(token: id) + "\n\nFim"
        let export = EditorMarkdownExport(contents: .init(text: text, images: [id: source]), maxPixelWidth: 2)
        let files = try #require(try export.fileWrapper().fileWrappers)
        let bytes = try #require(files["\(export.name).md"]?.regularFileContents)
        let markdown = String(decoding: bytes, as: UTF8.self)
        let name = "\(id.uuidString).png"
        #expect(markdown.contains("images/\(name)"))
        #expect(!markdown.contains("mural-colando:"))
        #expect(markdown.contains("\n\nFim"))
        let data = try #require(files["images"]?.fileWrappers?[name]?.regularFileContents)
        let image = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let resized = try #require(CGImageSourceCreateImageAtIndex(image, 0, nil))
        #expect(resized.width == 2)
        #expect(resized.height == 1)
        let original = try EditorMarkdownImage.encode(source, maxPixelWidth: 640, budget: png.count)
        #expect(original.data == png)
        #expect(throws: EditorMarkdownImage.Failure.tooLarge) {
            try EditorMarkdownImage.encode(source, maxPixelWidth: nil, budget: png.count - 1)
        }
    }

    @Test("Recusa imagens ausentes ou inválidas em vez de produzir um arquivo incompleto")
    func missingImage() {
        let id = UUID()
        let text = NoteImageMarkup.pendingLine(token: id)
        let export = EditorMarkdownExport(contents: .init(text: text), maxPixelWidth: nil)
        #expect(throws: TextEditorDraft.Failure.unreadableImage) { try export.fileWrapper() }
        #expect(throws: EditorMarkdownImage.Failure.invalidImage) {
            try EditorMarkdownImage.encode(.data(Data([0]), fileExtension: "png"), maxPixelWidth: nil, budget: 100)
        }
    }

    @Test("Marcador de imagem dentro de bloco de código não exige pasta e sai como arquivo simples")
    func imageMarkerInsideCodeFenceProducesRegularFile() throws {
        let id = UUID()
        let png = try makePNG()
        let source = NoteImagePaste.Source.data(png, fileExtension: "png")
        let text = "```\n" + NoteImageMarkup.pendingLine(token: id) + "\n```"
        let export = EditorMarkdownExport(contents: .init(text: text, images: [id: source]), maxPixelWidth: nil)
        #expect(!export.hasExportedImages)
        let wrapper = try export.fileWrapper()
        #expect(wrapper.isRegularFile)
    }

    private func makePNG() throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: 4, height: 2, bitsPerComponent: 8, bytesPerRow: 16, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let writer = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(writer, image, nil)
        try #require(CGImageDestinationFinalize(writer))
        return data as Data
    }
}
