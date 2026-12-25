import AppKit
import Foundation
import MuralKit
import Testing

@testable import MuralEditorKit

/// O rascunho que leva o texto do Editor do Buvard ao Buvard: ida e volta, só o que o texto cita, e a leitura que desconfia.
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

    @Test("Música de rascunho antigo volta sem os dados do catálogo, com o título e a referência")
    func legacyMusicIsStripped() throws {
        let id = UUID()
        let legacy = MusicSnapshot(
            kind: .album, catalogID: "1", title: "Disco", subtitle: "Artista", artworkFile: "capa.png", backgroundHex: "#0000ff",
            trackCount: 9)
        let draft = TextEditorDraft(text: "Oi", embeds: [id.uuidString: .music(legacy)])
        let contents = try draft.contents(in: FileManager.default.temporaryDirectory)
        #expect(contents.embeds[id] == .music(MusicSnapshot(kind: .album, catalogID: "1", title: "Disco")))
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

        var unsupported = TextEditorDraft(text: "Oi")
        unsupported.version = 0
        try save(unsupported)
        #expect(throws: TextEditorDraft.Failure.unreadable) { try TextEditorDraft.read(from: place) }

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
        #expect(!TextEditorDraft.isPlainFileName("a:b.png"))
        #expect(!TextEditorDraft.isPlainFileName(String(repeating: "a", count: 256)))
        #expect(!TextEditorDraft.isPlainFileName(".escondido"))
        #expect(!TextEditorDraft.isPlainFileName(".."))
    }

    @Test("O seletor lê arquivos dentro do limite e recusa fotos grandes antes da carga")
    func pickedPhotoLimit() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let photo = place.appending(path: "teste.png")
        let bytes = png()
        try bytes.write(to: photo)
        #expect(try BoundedPickedPhoto.read(photo).data == bytes)
        let large = place.appending(path: "grande.png")
        try sparseFile(at: large, bytes: TextEditorDraft.maximumImageBytes + 1)
        #expect(throws: BoundedPickedPhoto.Failure.tooLarge) { try BoundedPickedPhoto.read(large) }
    }

    // MARK: Tetos, links e cópias

    /// Um arquivo do tamanho pedido sem ocupar o disco: o tamanho lógico é o que a leitura confere.
    private func sparseFile(at url: URL, bytes: Int) throws {
        #expect(FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: Data([1])))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(bytes))
        try handle.close()
    }

    /// Um rascunho com as imagens dadas (nome do arquivo e tamanho), gravado direto na pasta.
    private func saveDraft(images: [(token: UUID, bytes: Int)], in place: URL) throws -> TextEditorDraft {
        var draft = TextEditorDraft(text: "Oi")
        for image in images {
            let name = "\(image.token.uuidString).png"
            try sparseFile(at: place.appending(path: name), bytes: image.bytes)
            draft.images[image.token.uuidString] = .init(fileName: name, needsPNGConversion: false)
        }
        try JSONEncoder().encode(draft).write(to: place.appending(path: TextEditorDraft.fileName))
        return draft
    }

    @Test("Pasta do rascunho que não existe é uma falha à parte, para o Buvard não avisar à toa")
    func missingFolder() async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "Sumiu-\(UUID().uuidString)", directoryHint: .isDirectory)
        #expect(throws: TextEditorDraft.Failure.missing) { try TextEditorDraft.read(from: place) }
        await #expect(throws: TextEditorDraft.Failure.missing) { try await TextEditorDraft.load(from: place) }
    }

    @Test("draft.json acima de 16 MB é recusado sem ser lido")
    func draftFileLimit() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        try sparseFile(at: place.appending(path: TextEditorDraft.fileName), bytes: TextEditorDraft.maximumBytes + 1)
        #expect(throws: TextEditorDraft.Failure.unreadable) { try TextEditorDraft.read(from: place) }
    }

    @Test("Imagem acima de 64 MB é recusada ao ler, e ao gravar não vai")
    func imageLimit() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let token = UUID()
        _ = try saveDraft(images: [(token, TextEditorDraft.maximumImageBytes + 1)], in: place)
        let draft = try TextEditorDraft.read(from: place)
        #expect(throws: TextEditorDraft.Failure.invalidAttachment(token.uuidString)) { try draft.contents(in: place) }

        let big = place.appending(path: "grande.png")
        try sparseFile(at: big, bytes: TextEditorDraft.maximumImageBytes + 1)
        let target = try folder()
        defer { try? FileManager.default.removeItem(at: target) }
        let contents = TextEditorDraft.Contents(text: "![](mural-colando:\(token.uuidString))", images: [token: .file(big)])
        #expect(throws: TextEditorDraft.Failure.unreadableImage) { try TextEditorDraft.write(contents, to: target) }
    }

    @Test("Mais de 50 imagens ou mais de 128 MB somadas não vão, nem ao gravar nem ao ler")
    func totalLimits() throws {
        let place = try folder()
        defer { try? FileManager.default.removeItem(at: place) }
        let many = (0...TextEditorDraft.maximumImageCount).map { _ in (UUID(), 10) }
        _ = try saveDraft(images: many, in: place)
        #expect(throws: TextEditorDraft.Failure.tooManyImages(many.count)) { try TextEditorDraft.read(from: place) }
        let sources = many.map { ($0.0, NoteImagePaste.Source.data(png(), fileExtension: "png")) }
        let tooMany = TextEditorDraft.Contents(text: "", images: Dictionary(uniqueKeysWithValues: sources))
        #expect(throws: TextEditorDraft.Failure.tooManyImages(many.count)) { try TextEditorDraft.write(tooMany, to: place) }
        #expect(TextEditorDraft.Failure.tooManyImages(many.count).advice?.contains("50") == true)

        let heavy = try folder()
        defer { try? FileManager.default.removeItem(at: heavy) }
        let each = TextEditorDraft.maximumImageBytes
        let draft = try saveDraft(images: [(UUID(), each), (UUID(), each), (UUID(), 1)], in: heavy)
        #expect(throws: TextEditorDraft.Failure.imagesTooLarge) { try draft.contents(in: heavy) }
        #expect(TextEditorDraft.Failure.imagesTooLarge.advice?.contains("128 MB") == true)
    }

    @Test("Rascunho automático além de 128 MB somadas: o texto vai, as imagens já guardadas ficam e a nova sai com a linha")
    func autosaveLeavesOutImagesOverTheTotal() throws {
        let previous = try folder()
        let target = try folder()
        defer {
            try? FileManager.default.removeItem(at: previous)
            try? FileManager.default.removeItem(at: target)
        }
        // O rascunho anterior já está no teto: duas imagens de 64 MB, em arquivos esparsos (quase nada no disco).
        let saved = [UUID(), UUID()]
        _ = try saveDraft(images: saved.map { ($0, TextEditorDraft.maximumImageBytes) }, in: previous)
        // As guardadas têm a origem sumida e voltam por cópia do rascunho anterior; lidas da origem, o teste gravaria 128 MB.
        let new = UUID()
        var images: [UUID: NoteImagePaste.Source] = [new: .data(png(), fileExtension: "png")]
        for token in saved { images[token] = .file(previous.appending(path: "sumiu.png")) }
        // A nova vem primeiro no texto: na ordem do texto, ela tiraria o lugar de uma guardada.
        let text = ([new] + saved).map(NoteImageMarkup.pendingLine(token:)).joined(separator: "\n\n") + "\n\nEscrito depois"

        let draft = try TextEditorDraft.write(
            .init(text: text, images: images), to: target, skippingUnreadableImages: true, reusingFrom: previous)
        #expect(Set(draft.images.keys) == Set(saved.map(\.uuidString)))
        #expect(draft.text.hasSuffix("Escrito depois") && !draft.text.contains(new.uuidString), "\(draft.text)")
        let files = try FileManager.default.contentsOfDirectory(atPath: target.path(percentEncoded: false))
        #expect(files.count == 3, "draft.json e as duas guardadas; o arquivo da nova não fica: \(files)")
        // A leitura estrita, a mesma da build publicada, aceita o rascunho.
        #expect(try TextEditorDraft.read(from: target).contents(in: target).images.count == 2)
    }

    @Test(
        "Rascunho automático: a imagem que não cabe no total nem chega à pasta nova, então gravá-la não tem como falhar",
        arguments: [false, true])
    func autosaveNeverWritesImagesOverTheTotal(fromFile: Bool) throws {
        let previous = try folder()
        let target = try folder()
        let originals = try folder()
        defer {
            for url in [previous, target, originals] { try? FileManager.default.removeItem(at: url) }
        }
        // O rascunho anterior já está no teto (duas imagens de 64 MB, esparsas); as guardadas voltam por cópia.
        let saved = [UUID(), UUID()]
        _ = try saveDraft(images: saved.map { ($0, TextEditorDraft.maximumImageBytes) }, in: previous)
        var images: [UUID: NoteImagePaste.Source] = [:]
        for token in saved { images[token] = .file(previous.appending(path: "sumiu.png")) }
        let new = UUID()
        let original = originals.appending(path: "nova.png")
        try png().write(to: original)
        images[new] = fromFile ? .file(original) : .data(png(), fileExtension: "png")
        // Uma pasta no lugar do arquivo da imagem nova: gravá-lo falharia, como num disco cheio.
        try FileManager.default.createDirectory(at: target.appending(path: "\(new.uuidString).png"), withIntermediateDirectories: false)
        let text = (saved + [new]).map(NoteImageMarkup.pendingLine(token:)).joined(separator: "\n\n") + "\n\nEscrito depois"

        let draft = try TextEditorDraft.write(
            .init(text: text, images: images), to: target, skippingUnreadableImages: true, reusingFrom: previous)
        #expect(Set(draft.images.keys) == Set(saved.map(\.uuidString)))
        #expect(try TextEditorDraft.read(from: target).text.hasSuffix("Escrito depois"))
    }

    @Test("Rascunho automático: imagem já guardada cujo original cresceu e não cabe mais no total fica com a cópia anterior")
    func autosaveKeepsTheEarlierCopyWhenTheOriginalGrew() throws {
        let previous = try folder()
        let target = try folder()
        let originals = try folder()
        defer {
            for url in [previous, target, originals] { try? FileManager.default.removeItem(at: url) }
        }
        let mebibyte = 1_048_576
        let others = [UUID(), UUID()]
        let grown = UUID()
        // As outras somam 126 MB (origem sumida, voltam por cópia) e sobram 2: a cópia anterior de 1 MB cabe, o original de 3 MB não.
        _ = try saveDraft(images: [(others[0], 64 * mebibyte), (others[1], 62 * mebibyte), (grown, mebibyte)], in: previous)
        let original = originals.appending(path: "foto.png")
        try sparseFile(at: original, bytes: 3 * mebibyte)
        var images: [UUID: NoteImagePaste.Source] = [grown: .file(original)]
        for token in others { images[token] = .file(previous.appending(path: "sumiu.png")) }
        let text = (others + [grown]).map(NoteImageMarkup.pendingLine(token:)).joined(separator: "\n\n")

        let draft = try TextEditorDraft.write(
            .init(text: text, images: images), to: target, skippingUnreadableImages: true, reusingFrom: previous)
        #expect(draft.images.count == 3, "a imagem que já estava guardada não cai fora")
        #expect(try TextEditorDraft.read(from: target).contents(in: target).images.count == 3)
    }

    @Test("Link simbólico no lugar do draft.json ou de uma imagem é recusado", arguments: [false, true])
    func symbolicLinksAreRefused(needsPNGConversion: Bool) throws {
        let place = try folder()
        let outside = try folder()
        defer {
            try? FileManager.default.removeItem(at: place)
            try? FileManager.default.removeItem(at: outside)
        }
        let token = UUID()
        let realImage = outside.appending(path: "fora.png")
        try png().write(to: realImage)
        let name = "\(token.uuidString).png"
        let linkedImage = place.appending(path: name)
        try FileManager.default.createSymbolicLink(at: linkedImage, withDestinationURL: realImage)
        let draft = TextEditorDraft(text: "Oi", images: [token.uuidString: .init(fileName: name, needsPNGConversion: needsPNGConversion)])
        let realDraft = outside.appending(path: "draft.json")
        try JSONEncoder().encode(draft).write(to: realDraft)
        try FileManager.default.createSymbolicLink(at: place.appending(path: TextEditorDraft.fileName), withDestinationURL: realDraft)
        #expect(throws: TextEditorDraft.Failure.unreadable) { try TextEditorDraft.read(from: place) }

        try FileManager.default.removeItem(at: place.appending(path: TextEditorDraft.fileName))
        try JSONEncoder().encode(draft).write(to: place.appending(path: TextEditorDraft.fileName))
        let read = try TextEditorDraft.read(from: place)
        #expect(throws: TextEditorDraft.Failure.invalidAttachment(token.uuidString)) { try read.contents(in: place) }

        let outgoing = TextEditorDraft.Contents(text: NoteImageMarkup.pendingLine(token: token), images: [token: .file(linkedImage)])
        #expect(throws: TextEditorDraft.Failure.unreadableImage) { try TextEditorDraft.write(outgoing, to: place) }
    }

    @Test("Com uma pasta de destino, as imagens são copiadas e o documento aponta para as cópias, que sobrevivem ao rascunho")
    func loadCopiesTheImages() async throws {
        let place = try folder()
        let copies = FileManager.default.temporaryDirectory.appending(path: "Copias-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer {
            try? FileManager.default.removeItem(at: place)
            try? FileManager.default.removeItem(at: copies)
        }
        let document = TextEditorDocument()
        document.insertImages([.data(png(), fileExtension: "png"), .needsPNGConversion(tiff())])
        try TextEditorDraft.write(document, to: place)

        let contents = try await TextEditorDraft.load(from: place, copyingImagesTo: copies)
        try FileManager.default.removeItem(at: place)
        #expect(contents.images.count == 2)
        for source in contents.images.values {
            switch source {
            case .file(let url):
                #expect(url.deletingLastPathComponent().standardizedFileURL == copies.standardizedFileURL)
                #expect(try Data(contentsOf: url) == png(), "a cópia continua depois de a pasta do rascunho sair")
            case .needsPNGConversion(let data): #expect(data == tiff())
            case .data: Issue.record("as imagens voltam como arquivo ou para converter")
            }
        }
        #expect(contents.makeDocument().hasImages)
    }

    /// O único teste de 16 MiB: fora da linha principal, para não atrasar os testes de prazo que rodam ao lado.
    @Test("draft.json acima do teto de leitura não é gravado")
    nonisolated func oversizedDraftIsNotWritten() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "Rascunho-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let contents = TextEditorDraft.Contents(text: String(repeating: "a", count: TextEditorDraft.maximumBytes))
        #expect(throws: TextEditorDraft.Failure.textTooLarge) { try TextEditorDraft.write(contents, to: place) }
        #expect(!FileManager.default.fileExists(atPath: place.appending(path: TextEditorDraft.fileName).path(percentEncoded: false)))
    }
}
