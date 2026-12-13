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
    func pdfDoesNotRepeatDerivedTitle() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, _) = try makeFixture(in: directory, withPhoto: false)
        let body = "Primeira linha única\n\nSegundo parágrafo"
        let item = BoardItem(kind: .text, title: ContentClassifier.title(forText: body), text: body)
        let url = directory.appendingPathComponent("derivado.pdf")
        try await NotePDFRenderer.write(item, model: model, completedMusic: [:], to: url)
        let text = try #require(PDFDocument(url: url)?.string)
        #expect(text.components(separatedBy: "Primeira linha única").count == 2)
    }

    @Test("várias notas viram uma pasta com um .md por nota, nomes repetidos numerados e cada imagem uma vez")
    func folderOfNotes() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("Saida", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let shared = directory.appendingPathComponent(photo)
        let other = directory.appendingPathComponent("1A2B3C4D-0000-4000-8000-000000000001.png")
        try Data([1]).write(to: shared)
        try Data([2]).write(to: other)
        let notes: [(name: String, output: NoteMarkdownOutput)] = [
            ("Plano", NoteMarkdownOutput(text: "um\n", images: [shared])),
            ("plano", NoteMarkdownOutput(text: "dois\n", images: [shared, other])),
            ("Plano", NoteMarkdownOutput(text: "três\n", images: [])),
        ]

        let folder = try NoteMarkdownFile.writeFolder(notes, name: "Mural – notas", in: output)

        #expect(folder.lastPathComponent == "Mural – notas")
        let files = Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
        #expect(files == ["Plano.md", "plano 2.md", "Plano 3.md", "imagens"])
        #expect(try String(contentsOf: folder.appendingPathComponent("Plano.md"), encoding: .utf8) == "um\n")
        #expect(try String(contentsOf: folder.appendingPathComponent("plano 2.md"), encoding: .utf8) == "dois\n")
        #expect(try String(contentsOf: folder.appendingPathComponent("Plano 3.md"), encoding: .utf8) == "três\n")
        let images = folder.appendingPathComponent("imagens", isDirectory: true)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: images.path)) == [photo, other.lastPathComponent])
        #expect(try Data(contentsOf: images.appendingPathComponent(photo)) == Data([1]))
    }

    @Test("gravação usa o nome localizado da subpasta de imagens carregado em cada saída e mantém os links válidos")
    func writeAndWriteFolderUseOutputImagesFolderName() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let firstImage = directory.appendingPathComponent("1A2B3C4D-0000-4000-8000-000000000002.png")
        let secondImage = directory.appendingPathComponent("1A2B3C4D-0000-4000-8000-000000000003.png")
        try Data([9]).write(to: firstImage)
        try Data([8]).write(to: secondImage)

        let germanLink = "Bilder/\(firstImage.lastPathComponent)"
        let spanishLink = "imágenes/\(secondImage.lastPathComponent)"
        let german = NoteMarkdownOutput(text: "![Foto](\(germanLink))\n", images: [firstImage], imagesFolderName: "Bilder")
        let spanish = NoteMarkdownOutput(text: "![Foto](\(spanishLink))\n", images: [secondImage], imagesFolderName: "imágenes")

        let singleFolder = try NoteMarkdownFile.write(german, name: "Notiz")
        defer { try? FileManager.default.removeItem(at: singleFolder.deletingLastPathComponent()) }
        #expect(try String(contentsOf: singleFolder.appendingPathComponent("Notiz.md"), encoding: .utf8) == german.text)
        #expect(FileManager.default.fileExists(atPath: singleFolder.appendingPathComponent(germanLink).path))

        let batchRoot = directory.appendingPathComponent("Batch", isDirectory: true)
        try FileManager.default.createDirectory(at: batchRoot, withIntermediateDirectories: true)
        let batchFolder = try NoteMarkdownFile.writeFolder(
            [("A", NoteMarkdownOutput(text: "sem foto\n", images: [])), ("B", german), ("C", spanish)],
            name: "Board – Notizen", in: batchRoot)
        #expect(try String(contentsOf: batchFolder.appendingPathComponent("B.md"), encoding: .utf8) == german.text)
        #expect(try String(contentsOf: batchFolder.appendingPathComponent("C.md"), encoding: .utf8) == spanish.text)
        #expect(FileManager.default.fileExists(atPath: batchFolder.appendingPathComponent(germanLink).path))
        #expect(FileManager.default.fileExists(atPath: batchFolder.appendingPathComponent(spanishLink).path))
    }

    @Test("falha ao copiar uma imagem não deixa pasta nenhuma")
    func folderOfNotesCleansUpOnFailure() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("Saida", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let missing = directory.appendingPathComponent("nao-existe.png")
        let notes: [(name: String, output: NoteMarkdownOutput)] = [
            ("A", NoteMarkdownOutput(text: "a\n", images: [])),
            ("B", NoteMarkdownOutput(text: "b\n", images: [missing])),
        ]

        #expect(throws: (any Error).self) { try NoteMarkdownFile.writeFolder(notes, name: "Mural – notas", in: output) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.path).isEmpty)
    }

    @Test("alvos da exportação: só as notas marcadas que valem, de cima para baixo e da esquerda para a direita")
    func exportTargetsFollowPosition() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Alvos")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let model = try #require(session.model)
        let right = try #require(model.importText("Direita", as: .text))
        let left = try #require(model.importText("Esquerda", as: .text))
        let low = try #require(model.importText("Embaixo", as: .sticky))
        let blank = model.createNote()
        let folder = model.createFolder(named: "Pasta")
        model.move(right.id, to: BoardPoint(x: 400, y: 0))
        model.move(left.id, to: BoardPoint(x: 0, y: 0))
        model.move(low.id, to: BoardPoint(x: 100, y: 600))
        model.move(blank.id, to: BoardPoint(x: 200, y: 200))
        model.move(folder.id, to: BoardPoint(x: 300, y: 300))

        session.select([low.id, right.id, left.id, blank.id, folder.id])
        #expect(session.noteExportTargetIDs == [left.id, right.id, low.id])
        #expect(session.noteExportTargetID == nil)

        session.select([right.id, folder.id])
        #expect(session.noteExportTargetIDs == [right.id])
        #expect(session.noteExportTargetID == right.id)

        session.select([folder.id, blank.id])
        #expect(session.noteExportTargetIDs.isEmpty)
        await session.handleWindowWillClose()
    }

    /// Uma janela com duas notas, num mural de nome único (o nome da pasta exportada sai dele).
    private func makeSessionWithTwoNotes(in directory: URL) async throws -> (session: BoardWindowSession, ids: [UUID]) {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Notas-\(UUID().uuidString.prefix(8))")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let model = try #require(session.model)
        let first = try #require(model.importText("Um", as: .text))
        let second = try #require(model.importText("Dois", as: .text))
        return (session, [first.id, second.id])
    }

    /// A pasta `name` dentro de alguma `MuralExport-<uuid>` da pasta temporária; o nome do mural é único, então só vem de quem a fez.
    private func exportedFolder(named name: String) -> URL? {
        let temporary = FileManager.default.temporaryDirectory
        let containers = (try? FileManager.default.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? []
        return containers.filter { $0.lastPathComponent.hasPrefix("MuralExport-") }
            .map { $0.appendingPathComponent(name, isDirectory: true) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Espera pela condição, com prazo folgado, em vez de um tempo fixo (a suíte inteira disputa o ator principal).
    private func wait(until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(50)) }
    }

    @Test("exportar várias notas deixa a pasta pronta para o painel de salvar, que a apaga ao terminar")
    func exportNotesHandsTheFolderToThePanel() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, ids) = try await makeSessionWithTwoNotes(in: directory)
        let folderName = BoardName.sanitized("\(session.title) – notas")

        session.exportNotes(ids, music: FakeMusic(arguments: []))
        try await wait(until: { session.fileExport.document != nil })

        let folder = try #require(exportedFolder(named: folderName), "a pasta das notas deveria existir")
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) == ["Um.md", "Dois.md"])
        #expect(session.fileExport.isExporterPresented)
        session.fileExport.finish()
        #expect(exportedFolder(named: folderName) == nil, "terminar o painel apaga a pasta temporária")
        await session.handleWindowWillClose()
    }

    @Test("se outro painel de salvar abriu durante o preparo, a pasta pronta é apagada")
    func exportNotesCleansUpWhenThePanelIsTaken() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, ids) = try await makeSessionWithTwoNotes(in: directory)
        let folderName = BoardName.sanitized("\(session.title) – notas")

        session.exportNotes(ids, music: FakeMusic(arguments: []))
        #expect(session.exportProgress != nil, "o preparo começou")
        // O painel é ocupado antes de o preparo terminar: `present` vai recusar a pasta pronta.
        let occupied = directory.appendingPathComponent("ocupado", isDirectory: true)
        try FileManager.default.createDirectory(at: occupied, withIntermediateDirectories: true)
        let other = occupied.appendingPathComponent("outro.txt")
        try Data("x".utf8).write(to: other)
        #expect(
            session.fileExport.present(
                other, contentType: .plainText, name: "outro", failure: SessionNotice(title: "x", message: "x")))
        try await wait(until: { session.exportProgress == nil })

        #expect(session.exportProgress == nil, "o preparo terminou")
        #expect(exportedFolder(named: folderName) == nil, "a pasta que ninguém vai mostrar não fica na pasta temporária")
        session.fileExport.finish()
        await session.handleWindowWillClose()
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

    @Test("foto já ausente ao converter não vira uma exportação silenciosamente incompleta")
    func missingBeforeConversion() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, note) = try makeFixture(in: directory, withPhoto: true)
        let url = try #require(model.noteImageURL(named: photo))
        try FileManager.default.removeItem(at: url)
        let result = await NoteMarkdownFile.output(for: note, model: model, music: FakeMusic(arguments: []), includingImages: true)
        #expect(result.images == [url])
        #expect(result.text.contains("![Foto](imagens/\(photo))"))
        let error = #expect(throws: MarkdownAttachmentError.self) { try NoteMarkdownFile.write(result, name: "Ausente") }
        #expect(error?.name == "Ausente")
    }

    @Test("nem pasta, nem arquivo vazio, nem link simbólico podem substituir a foto")
    func invalidPhotoFiles() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let empty = directory.appendingPathComponent("vazio.png")
        try Data().write(to: empty)
        let target = directory.appendingPathComponent(photo)
        try Data([42]).write(to: target)
        let link = directory.appendingPathComponent("link.png")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        for image in [empty, link, directory] {
            let output = NoteMarkdownOutput(text: "Foto", images: [image])
            #expect(throws: MarkdownAttachmentError.self) { try NoteMarkdownFile.write(output, name: "Nota") }
        }
    }

    @Test("notas com títulos Unicode equivalentes e imagens distintas de mesmo nome não se sobrescrevem")
    func normalizedNamesAndDuplicateImages() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = directory.appendingPathComponent(photo)
        let other = directory.appendingPathComponent("origem", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let second = other.appendingPathComponent(photo)
        try Data([1]).write(to: first)
        try Data([2]).write(to: second)
        let a = NoteMarkdownOutput(text: "Um", images: [first])
        let b = NoteMarkdownOutput(text: "Dois", images: [second])
        #expect(throws: MarkdownAttachmentError.self) {
            try NoteMarkdownFile.writeFolder([("Café", a), ("Cafe\u{301}", b)], name: "Notas", in: directory)
        }
        let folder = try NoteMarkdownFile.writeFolder([("Café", a), ("Cafe\u{301}", a)], name: "../Notas", in: directory)
        #expect(folder.lastPathComponent == "-Notas")
        #expect(try Data(contentsOf: folder.appendingPathComponent("Café 2.md")) == Data("Um".utf8))
    }

    @Test("a prévia e o documento reunido mantêm a ordem, o Markdown e os bytes originais da foto")
    func combinedMarkdownOnDisk() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, note) = try makeFixture(in: directory, withPhoto: true)
        let bytes = try #require(
            Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
        try bytes.write(to: #require(model.noteImageURL(named: photo)))
        let first = await NoteMarkdownFile.output(for: note, model: model, music: FakeMusic(arguments: []), includingImages: true)
        var second = note
        second.title = "Café e chá 🍵"
        second.text = "Última linha\n\n![Segunda](\(photo))"
        let last = await NoteMarkdownFile.output(for: second, model: model, music: FakeMusic(arguments: []), includingImages: true)
        let merged = NoteMarkdownFile.combined([first, last])
        #expect(merged.images.count == 1)
        let folder = try NoteMarkdownFile.write(merged, name: "Seleção")
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let saved = try String(contentsOf: folder.appendingPathComponent("Seleção.md"), encoding: .utf8)
        #expect(saved == first.text + "\n---\n\n" + last.text)
        #expect(saved.contains("Café e chá 🍵"))
        #expect(saved.contains("Faixa Inventada — Artista"))
        #expect(saved.components(separatedBy: "imagens/\(photo)").count == 3)
        #expect(try Data(contentsOf: folder.appendingPathComponent("imagens/\(photo)")) == bytes)
    }

    @Test("uma referência interna sem conteúdo impede salvar tanto a nota quanto o lote")
    func unresolvedCard() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, _) = try makeFixture(in: directory, withPhoto: false)
        for text in [NoteImageMarkup.pendingLine(token: UUID()), NoteImageMarkup.cardLine(id: cardID, title: "Órfão")] {
            let item = BoardItem(kind: .text, title: "Pendente", text: text)
            let output = await NoteMarkdownFile.output(for: item, model: model, music: FakeMusic(arguments: []), includingImages: true)
            #expect(output.hasUnresolvedAttachments)
            #expect(throws: MarkdownAttachmentError.self) { try NoteMarkdownFile.write(output, name: item.title) }
            #expect(throws: MarkdownAttachmentError.self) {
                try NoteMarkdownFile.writeFolder([(item.title, output)], name: "Notas", in: directory)
            }
        }
    }

    @Test("o seletor vê o mural inteiro e o rascunho sem publicar nem alterar a seleção")
    func exportSelectionIsIndependent() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, ids) = try await makeSessionWithTwoNotes(in: directory)
        let model = try #require(session.model)
        let folder = model.createFolder(named: "Pasta")
        let nested = try #require(model.importText("Na pasta", as: .text, into: folder.id))
        _ = try #require(model.importText("Post-it", as: .sticky))
        let draft = model.createNote()
        session.setNoteDraft(NoteDraft(title: "Novo", text: "Digitando"), for: draft.id)
        session.select([ids[0]])
        let choices = session.markdownCandidates
        #expect(Set(choices.map(\.id)) == Set(ids + [nested.id, draft.id]))
        #expect(choices.first { $0.id == draft.id }?.text == "Digitando")
        #expect(session.noteExportTargetIDs == [ids[0]])
        #expect(session.noteDrafts[draft.id]?.text == "Digitando")
        await session.handleWindowWillClose()
    }

    @Test("a exportação respeita bloqueio, permissão e revogação de música por mural")
    func exportRespectsConsent() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, _) = try await makeSessionWithTwoNotes(in: directory)
        let model = try #require(session.model)
        let consent = RemoteContentConsent(directory: directory)
        session.exportConsent = consent
        let fake = FakeMusic(arguments: [])
        let address = "https://music.apple.com/br/song/faixa-inventada/2"
        let item = BoardItem(kind: .text, title: "Ouvir", text: address)
        #expect(RemoteContentConsent.containsWebContent(Board(items: [item])))
        consent.block(session.boardID)
        let blocked = await session.markdownOutput(for: item, model: model, music: fake)
        #expect(blocked.text.contains(address))
        #expect(fake.lookupCalls.isEmpty)
        consent.allow(session.boardID)
        let allowed = await session.markdownOutput(for: item, model: model, music: fake)
        #expect(allowed.text.contains("Artista"))
        #expect(allowed.text.contains(address))
        #expect(fake.lookupCalls.count == 1)
        consent.block(session.boardID)
        let revoked = await session.markdownOutput(for: item, model: model, music: fake)
        #expect(revoked == blocked)
        #expect(fake.lookupCalls.count == 1)
        await session.handleWindowWillClose()
    }

    @Test("nota mista em disco conserva conteúdo, limita dados pessoais e elimina referências internas")
    func mixedCardsInSavedMarkdown() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (model, _) = try makeFixture(in: directory, withPhoto: false)
        let address = try #require(URL(string: "https://example.com/artigo?utm_source=teste"))
        let cards: [EmbeddedCard] = [
            .music(MusicSnapshot(kind: .song, title: "Trem", subtitle: "Trio", albumTitle: "Viagem", duration: 62)),
            .contact(ContactSnapshot(givenName: "Ana", phones: [.init(value: "555-0100")], emails: [.init(value: "ana@example.com")])),
            .reminder(
                ReminderSnapshot(
                    identifier: "lembrete-privado", title: "Revisar", notes: "confidencial", isCompleted: true,
                    listTitle: "Particular")),
            .link(LinkInfo(url: address, pageTitle: "Artigo", summary: "Para ler")),
        ]
        var attachments: [NoteAttachment] = []
        var body = "Início 🍂"
        for card in cards {
            let id = UUID()
            attachments.append(
                NoteAttachment(fileName: NoteImageMarkup.cardAttachmentName(for: id), pixelWidth: 0, pixelHeight: 0, card: card))
            body += "\n\n" + NoteImageMarkup.cardLine(id: id, title: card.title)
        }
        body += "\n\nFim."
        let item = BoardItem(kind: .text, title: "Roteiro", text: body, caption: "Versão final", tags: ["Casa"], attachments: attachments)
        let output = await NoteMarkdownFile.output(for: item, model: model, music: FakeMusic(arguments: []), includingImages: true)
        let file = try NoteMarkdownFile.write(output, name: "Roteiro")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let saved = try String(contentsOf: file, encoding: .utf8)
        #expect(saved == output.text)
        for expected in [
            "# Roteiro", "Versão final", "Casa", "Início 🍂", "**Música** · Trem — Trio · Viagem · 1:02",
            "**Contato** · Ana", "- [x] Revisar", "[Artigo](https://example.com/artigo)", "Para ler", "Fim.",
        ] {
            #expect(saved.contains(expected))
        }
        for omitted in ["555-0100", "ana@example.com", "lembrete-privado", "confidencial", "Particular", "mural-card:", "utm_source"] {
            #expect(!saved.contains(omitted))
        }
    }
}
