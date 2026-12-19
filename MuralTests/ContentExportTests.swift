import AppKit
import MuralKit
import PDFKit
import SwiftUI
import Testing

@testable import Mural

@Suite("Conteúdo local e remoto no mesmo mural")
@MainActor
struct ContentExportTests {
    @Test("Nota, imagem, capa e cópias preservam o original e o bloqueio na importação")
    func roundTrip() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let library = BoardLibrary(rootDirectory: root)
        let route = try await library.createNamedBoard("Original")
        let repository = try await library.repository(for: route)
        var snapshot = try #require(try await library.open(route))
        let previews = root.appendingPathComponent("Originais")
        try files.createDirectory(at: previews, withIntermediateDirectories: true)
        for file in ["pagina.png", "icone.png", "arte.png"] {
            let data = try await FixtureMusicArtworkFetcher().fetchArtwork(at: previews.appendingPathComponent(file))
            try data.write(to: previews.appendingPathComponent(file))
        }
        let music = MusicSnapshot(
            kind: .song, catalogID: "2", storefront: "br", libraryID: "LIB01",
            url: URL(string: "https://music.apple.com/br/album/disco/1?i=2"), title: "Faixa01", subtitle: "Grupo01", artworkFile: "arte.png"
        )
        let link = LinkInfo(
            url: try #require(URL(string: "https://example.test/p?utm_source=T01")), pageTitle: "Pagina01", summary: "Resumo01",
            previewImageFile: "pagina.png", iconFile: "icone.png", preview: .ready(fetchedAt: .now))
        let songID = UUID()
        let linkID = UUID()
        let note = BoardItem(
            kind: .text, title: "Nota01",
            text: NoteImageMarkup.cardLine(id: songID, title: music.title) + "\n\n"
                + NoteImageMarkup.cardLine(id: linkID, title: "Pagina01"),
            attachments: [
                NoteAttachment(
                    fileName: NoteImageMarkup.cardAttachmentName(for: songID), pixelWidth: 0, pixelHeight: 0, card: .music(music)),
                NoteAttachment(fileName: NoteImageMarkup.cardAttachmentName(for: linkID), pixelWidth: 0, pixelHeight: 0, card: .link(link)),
            ])
        let place = PlaceInfo(latitude: 12.25, longitude: 31.25, name: "Local01", address: "Rua01")
        let map = try #require(PlaceSearchModel.draft(for: place, mode: .place))
        let city = try #require(PlaceSearchModel.draft(for: place, mode: .city))
        let book = BookSearchResult(
            id: 7, title: "Livro01", author: "Autor01", storeURL: try #require(URL(string: "https://books.apple.com/br/book/livro/id7")),
            thumbnailURL: nil, coverURL: nil, summary: "Sinopse01", genres: [], releaseYear: nil)
        snapshot.board = Board(items: [
            note,
            BoardItem(kind: .music, title: music.title, position: .init(x: 340, y: 0), music: music),
            BoardItem(kind: .link, title: "Meu01", position: .init(x: 680, y: 0), link: link, titleSetByUser: true),
            BoardItem(kind: .appLink, title: "Mapa01", position: .init(x: 0, y: 430), appLink: map.snapshot),
            BoardItem(kind: .appLink, title: "Tempo01", position: .init(x: 340, y: 430), appLink: city.snapshot),
            BoardItem(kind: .appLink, title: "Livro01", position: .init(x: 680, y: 430), appLink: book.appLinkDraft.snapshot),
        ])
        snapshot.manifest.contentRevision += 1
        snapshot.workspace.contentRevision = snapshot.manifest.contentRevision
        try await repository.save(snapshot)
        let original = try #require(try await library.open(route))
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let model = try #require(session.model)
        let saved = try #require(model.item(id: note.id))
        let output = NoteMarkdownFile.output(for: saved, model: model, includingImages: true)
        let file = try NoteMarkdownFile.write(output, name: "Nota01")
        defer { try? files.removeItem(at: file.deletingLastPathComponent()) }
        let markdown = try String(contentsOf: file, encoding: .utf8)
        let clipboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        defer { clipboard.releaseGlobally() }
        session.copyNoteAsMarkdown(note.id, pasteboard: clipboard)
        await waitUntil("copiar a nota") { session.exportProgress == nil }
        #expect(clipboard.string(forType: .string) == markdown)
        #expect(markdown.contains("music.apple.com") && markdown.contains("example.test/p"))
        let pdf = root.appendingPathComponent("Nota01.pdf")
        try await NotePDFRenderer.write(saved, model: model, to: pdf)
        let printed = try #require(PDFDocument(url: pdf)?.string)
        for text in [markdown, printed] {
            for marker in ["Grupo01", "Faixa01", "Pagina01"] { #expect(text.contains(marker)) }
            for marker in ["LIB01", "arte.png", "utm_source", "mural-card:"] { #expect(!text.contains(marker)) }
        }
        for directory in [root.appendingPathComponent("Vazio"), previews] {
            let images = LinkPreviewFiles(directory: directory)
            let png = await BoardImageExporter.render(board: original.board, model: model, linkPreviewFiles: images, colorScheme: .light)
            let cover = await BoardCoverRenderer.render(board: original.board, model: model, linkPreviewFiles: images, palette: .neutral)
            #expect(png != nil && cover != nil)
            #expect(model.board == original.board)
        }
        let consent = RemoteContentConsent(directory: root)
        for includeLocation in [false, true] {
            let package = try await library.exportPackage(
                route, profile: .share(includeLocation: includeLocation), previewsDirectory: previews)
            func read<T: Decodable>(_ file: String, as type: T.Type) throws -> T {
                try JSONDecoder().decode(type, from: Data(contentsOf: package.appendingPathComponent(file)))
            }
            let board = try read("board.json", as: Board.self)
            let manifest = try read("manifest.json", as: BoardManifest.self)
            let workspace = try read("view-state.json", as: BoardWorkspaceState.self)
            #expect(manifest.previewsIncluded == true && manifest.cloud == nil)
            #expect(workspace.readingPositions.isEmpty && workspace.path.isEmpty)
            let contents = try files.contentsOfDirectory(atPath: package.appendingPathComponent("Previews").path)
            #expect(contents.sorted() == ["icone.png", "pagina.png"])
            let quarantine = "com.apple.quarantine"
            if getxattr(previews.appendingPathComponent("pagina.png").path, quarantine, nil, 0, 0, XATTR_NOFOLLOW) >= 0 {
                let exported = package.appendingPathComponent("Previews/pagina.png")
                #expect(getxattr(exported.path, quarantine, nil, 0, 0, XATTR_NOFOLLOW) >= 0)
            }
            let items = package.appendingPathComponent("Items")
            if files.fileExists(atPath: items.path) {
                #expect(try files.contentsOfDirectory(atPath: items.path).isEmpty)
            }
            let track = try #require(board.items.first { $0.music != nil }?.music)
            #expect(track.artworkFile == nil && track.libraryID == nil && track.subtitle == "Grupo01")
            #expect(board.items.contains { $0.title == "Meu01" && $0.titleSetByUser })
            #expect(board.items.contains { $0.appLink?.place?.address == "Rua01" })
            #expect(board.items.contains { $0.appLink?.app == .weather && $0.appLink?.place?.latitude == 12.25 })
            #expect(board.items.contains { $0.appLink?.book?.author == "Autor01" })
            let json = try String(contentsOf: package.appendingPathComponent("board.json"), encoding: .utf8)
            for marker in ["Sinopse01", "LIB01", "arte.png", "utm_source"] { #expect(!json.contains(marker)) }
            let imported = try await library.importPackageWithReport(
                from: package, previewsDirectory: { root.appendingPathComponent($0.rawValue.uuidString) },
                beforePublishing: { id in try await consent.blockStrictly(id) })
            #expect(RemoteContentConsent(directory: root).isBlocked(imported.boardID))
            let copy = try #require(try await library.open(imported.route))
            #expect(copy.board.items.first { $0.id == note.id }?.attachments == board.items.first { $0.id == note.id }?.attachments)
            #expect(try await library.open(route)?.board == original.board)
        }
        await session.handleWindowWillClose()
    }
}
