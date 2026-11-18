import Foundation
import MuralKit
import PDFKit
import Testing
import UniformTypeIdentifiers

@testable import Mural

@Suite("Arquivo Markdown de uma nota")
@MainActor
struct NoteMarkdownFileTests {
    private let cardID = UUID(uuidString: "5B0F4C2E-8C0B-4B1F-9D75-3E1A7F2A9C01")!
    private let photo = "7C1D5E3F-9D1C-4C2A-8E86-4F2B8A3BAD02.png"

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MuralNoteFile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Um mural com uma nota que cita uma música pobre (só id) e, se pedido, uma foto gravada em `Items/`.
    private func makeFixture(in directory: URL, withPhoto: Bool) throws -> (model: BoardModel, note: BoardItem) {
        let poor = MusicSnapshot(kind: .song, catalogID: "2", storefront: "br", title: "Faixa Inventada")
        var text = "Antes\n\n\(NoteImageMarkup.cardLine(id: cardID, title: poor.title))\n\nDepois"
        if withPhoto { text += "\n\n![Foto](\(photo) \"50%\")\n" }
        let note = BoardItem(
            kind: .text, title: "Roteiro: 1/2", text: text,
            attachments: [
                NoteAttachment(
                    fileName: NoteImageMarkup.cardAttachmentName(for: cardID), pixelWidth: 0, pixelHeight: 0, card: .music(poor))
            ])
        let store = BoardStore(directory: directory.appendingPathComponent("Pacote", isDirectory: true))
        try FileManager.default.createDirectory(at: store.itemsDirectory, withIntermediateDirectories: true)
        if withPhoto { try Data([1, 2, 3]).write(to: store.itemsDirectory.appendingPathComponent(photo)) }
        return (BoardModel(board: Board(items: [note]), store: store, persistence: .deferred), note)
    }

    @Test("nota com música e imagem vira uma pasta com Nome.md e imagens/, sem nada interno")
    func folderWithImages() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, note) = try makeFixture(in: directory, withPhoto: true)
        let fake = FakeMusic(arguments: [])

        let output = await NoteMarkdownFile.output(for: note, model: model, music: fake, includingImages: true)
        let folder = try NoteMarkdownFile.write(output, name: "Roteiro- 1-2")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) && isDirectory.boolValue)
        let text = try String(contentsOf: folder.appendingPathComponent("Roteiro- 1-2.md"), encoding: .utf8)
        #expect(!text.contains("mural-card:"))
        #expect(text.contains("![Foto](imagens/\(photo))"))
        #expect(!text.contains("50%"))
        #expect(text.contains("**Música** · Faixa Inventada — Artista"))
        #expect(try Data(contentsOf: folder.appendingPathComponent("imagens/\(photo)")) == Data([1, 2, 3]))
        #expect(fake.lookupCalls.count == 1)
    }

    @Test("nota sem imagem vira um único .md")
    func singleMarkdownFile() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, note) = try makeFixture(in: directory, withPhoto: false)

        let output = await NoteMarkdownFile.output(for: note, model: model, music: FakeMusic(arguments: []), includingImages: true)
        let file = try NoteMarkdownFile.write(output, name: "Nota")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

        #expect(output.images.isEmpty)
        #expect(file.lastPathComponent == "Nota.md")
        #expect(try String(contentsOf: file, encoding: .utf8) == output.text)
    }

    @Test("para copiar, a imagem vira só o texto alternativo e nenhum arquivo vai junto")
    func copyKeepsAltTextOnly() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, note) = try makeFixture(in: directory, withPhoto: true)

        let output = await NoteMarkdownFile.output(for: note, model: model, music: FakeMusic(arguments: []), includingImages: false)
        #expect(output.images.isEmpty)
        #expect(output.text.contains("\nFoto\n"))
        #expect(!output.text.contains(photo))
    }

    @Test("música que o catálogo não responde sai como título com link, sem nada interno")
    func musicWithoutAnswerFallsBack() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, note) = try makeFixture(in: directory, withPhoto: false)

        let denied = FakeMusic(arguments: ["-fakeMusicDenied"])
        let output = await NoteMarkdownFile.output(for: note, model: model, music: denied, includingImages: false)
        #expect(output.text.contains("**Música** · Faixa Inventada"))
        #expect(!output.text.contains("Artista"))
        #expect(!output.text.contains("mural-card:"))
        #expect(denied.lookupCalls.isEmpty)
    }

    @Test("nota em edição exporta o texto do rascunho, mesmo quando o mural o recusa")
    func draftIsExported() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Rascunho")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let model = try #require(session.model)
        let note = try #require(model.importText("Texto original", as: .text))
        session.setNoteDraft(NoteDraft(title: "Título novo", text: "Texto do rascunho"), for: note.id)
        model.isReadOnly = true

        let item = try #require(session.noteForExport(note.id))
        #expect(item.text == "Texto do rascunho")
        #expect(item.title == "Título novo")
        #expect(BoardWindowSession.exportName(for: item) == "Título novo")
        #expect(BoardWindowSession.exportName(for: BoardItem(kind: .text, title: "  ", text: "x")) == "Nota")
        await session.handleWindowWillClose()
    }

    @Test("PDF da nota: arquivo gravado com páginas, e a nota em edição usa o rascunho")
    func pdfBranchUsesDraft() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("PDF")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let model = try #require(session.model)
        let note = try #require(model.importText("Texto original", as: .text))
        session.setNoteDraft(NoteDraft(title: "Título novo", text: "Texto do rascunho"), for: note.id)
        model.isReadOnly = true

        let item = try #require(session.noteForExport(note.id))
        let (url, type) = try await session.noteFile(
            for: item, name: "Título novo", format: .pdf, model: model, music: FakeMusic(arguments: []))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(type == .pdf)
        #expect(url.lastPathComponent == "Título novo.pdf")
        let pdf = try #require(PDFDocument(url: url))
        #expect(pdf.pageCount > 0)
        let text = pdf.string ?? ""
        #expect(text.contains("Texto do rascunho"))
        #expect(!text.contains("Texto original"))
        await session.handleWindowWillClose()
    }

    @Test("PDF de nota com título derivado do texto não repete a primeira linha")
    func pdfDoesNotRepeatDerivedTitle() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, _) = try makeFixture(in: directory, withPhoto: false)
        let body = "Primeira linha única\n\nSegundo parágrafo"
        let item = BoardItem(kind: .text, title: ContentClassifier.title(forText: body), text: body)
        let url = directory.appendingPathComponent("derivado.pdf")
        try NotePDFRenderer.write(item, model: model, completedMusic: [:], to: url)
        let text = try #require(PDFDocument(url: url)?.string)
        #expect(text.components(separatedBy: "Primeira linha única").count == 2)
    }

    @Test("nota nova em edição com texto digitado já pode ser exportada")
    func exportEnabledByDraft() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Vazia")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let model = try #require(session.model)
        let id = model.createNote().id
        #expect(!session.canExportNote(id))
        session.setNoteDraft(NoteDraft(title: "", text: "Digitado agora"), for: id)
        #expect(session.canExportNote(id))
        await session.handleWindowWillClose()
    }
}
