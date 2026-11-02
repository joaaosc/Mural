import AppKit
import Foundation
import MuralKit
import Testing

@testable import MuralEditorKit

/// O rascunho que leva o texto do Editor do Mural ao Mural: ida e volta, só o que o texto cita, e a leitura que desconfia.
@MainActor
@Suite("Rascunho do editor de texto")
struct TextEditorDraftTests {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "Rascunho-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func png() -> Data {
        let image = NSImage(size: NSSize(width: 16, height: 8), flipped: false) { rect in
            NSColor.blue.setFill()
            rect.fill()
            return true
        }
        return NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .png, properties: [:])!
    }

    private func tiff() -> Data {
        NSImage(size: NSSize(width: 4, height: 4)).tiffRepresentation ?? Data([1, 2, 3])
    }

    @Test("Ida e volta: texto, cartões e imagens chegam iguais, e as imagens viram arquivos na pasta")
    func roundTrip() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let document = TextEditorDocument()
        document.text = "Visita à obra.\n\n"
        document.insertCards([.contact(ContactSnapshot(givenName: "Fulana", familyName: "de Tal"))])
        document.insertImages([.data(png(), fileExtension: "png"), .needsPNGConversion(tiff())])
        // Sem o campo, o texto entra colado à última linha: a quebra separa o bloco da imagem, como o campo faria.
        document.insertText("\n\nFim.\n\n\n")

        let written = try TextEditorDraft.write(document, to: place)
        #expect(written.text == document.deliverableText, "sem as quebras do fim")
        #expect(written.embeds.count == 1, "\(written.text)")
        #expect(written.images.count == 2, "\(written.text)")
        let files = try FileManager.default.contentsOfDirectory(atPath: place.path(percentEncoded: false)).sorted()
        #expect(files.count == 3 && files.contains(TextEditorDraft.fileName), "\(files)")

        let read = try TextEditorDraft.read(from: place)
        #expect(read == written)
        let back = try read.makeDocument(in: place)
        #expect(back.text == document.deliverableText)
        #expect(back.embeds == document.embeds)
        #expect(back.images.count == 2 && back.hasImages && back.hasEmbeds)
        for (token, source) in back.images {
            switch source {
            case .file(let url): #expect(url.lastPathComponent == "\(token.uuidString).png")
            case .needsPNGConversion(let data): #expect(data == tiff())
            case .data: Issue.record("as imagens voltam como arquivo ou para converter")
            }
        }
    }

    @Test("Só vai o que o texto cita: o cartão apagado (que o ⌘Z guardava) fica de fora")
    func onlyReferencedParts() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let document = TextEditorDocument()
        document.insertCards([.contact(ContactSnapshot(givenName: "Ana"))])
        document.embeds[UUID()] = .contact(ContactSnapshot(givenName: "Apagada"))
        document.images[UUID()] = .data(png(), fileExtension: "png")
        let draft = try TextEditorDraft.write(document, to: place)
        #expect(draft.embeds.count == 1 && draft.images.isEmpty)
    }

    @Test("Imagem colada de um arquivo vai junto, copiada para a pasta")
    func copiesFileImages() throws {
        let place = try folder()
        let source = try folder()
        defer {
            try? FileManager.default.removeItem(at: place)
            try? FileManager.default.removeItem(at: source)
        }
        let file = source.appending(path: "foto.JPEG")
        try png().write(to: file)
        let document = TextEditorDocument()
        document.insertImages([.file(file)])
        let draft = try TextEditorDraft.write(document, to: place)
        let image = try #require(draft.images.values.first)
        #expect(image.fileName.hasSuffix(".jpg") && !image.needsPNGConversion)
        #expect(FileManager.default.fileExists(atPath: place.appending(path: image.fileName).path(percentEncoded: false)))
    }

    @Test("Um arquivo de imagem que sumiu impede o rascunho, em vez de ir sem ele")
    func missingFileFails() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let document = TextEditorDocument()
        document.insertImages([.file(place.appending(path: "nao-existe.png"))])
        #expect(throws: TextEditorDraft.Failure.unreadableImage) { try TextEditorDraft.write(document, to: place) }
    }

    @Test("A leitura recusa rascunho sem arquivo, de versão mais nova, com caminho no nome ou marcador inválido")
    func readingRejectsBadDrafts() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        #expect(throws: TextEditorDraft.Failure.unreadable) { try TextEditorDraft.read(from: place) }

        func save(_ draft: TextEditorDraft) throws {
            try JSONEncoder().encode(draft).write(to: place.appending(path: TextEditorDraft.fileName))
        }
        var newer = TextEditorDraft(text: "Oi")
        newer.version = TextEditorDraft.currentVersion + 1
        try save(newer)
        #expect(throws: TextEditorDraft.Failure.newerVersion(newer.version)) { try TextEditorDraft.read(from: place) }

        let token = UUID().uuidString
        try save(TextEditorDraft(text: "Oi", images: [token: .init(fileName: "../fora.png", needsPNGConversion: false)]))
        #expect(throws: TextEditorDraft.Failure.invalidAttachment(token)) { try TextEditorDraft.read(from: place) }

        try save(TextEditorDraft(text: "Oi", embeds: ["nao-e-uuid": .contact(ContactSnapshot(givenName: "Ana"))]))
        #expect(throws: TextEditorDraft.Failure.invalidAttachment("nao-e-uuid")) { try TextEditorDraft.read(from: place) }

        try Data("{".utf8).write(to: place.appending(path: TextEditorDraft.fileName))
        #expect(throws: TextEditorDraft.Failure.unreadable) { try TextEditorDraft.read(from: place) }
    }

    @Test("Montar o documento falha quando o arquivo de uma imagem falta")
    func documentNeedsTheImageFiles() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let token = UUID().uuidString
        let draft = TextEditorDraft(text: "Oi", images: [token: .init(fileName: "\(token).png", needsPNGConversion: false)])
        #expect(throws: TextEditorDraft.Failure.invalidAttachment(token)) { try draft.makeDocument(in: place) }
    }

    @Test("Nome de arquivo do rascunho é só um nome")
    func plainFileNames() {
        #expect(TextEditorDraft.isPlainFileName("abc.png"))
        #expect(!TextEditorDraft.isPlainFileName(""))
        #expect(!TextEditorDraft.isPlainFileName("a/b.png"))
        #expect(!TextEditorDraft.isPlainFileName(".escondido"))
        #expect(!TextEditorDraft.isPlainFileName(".."))
    }
}
