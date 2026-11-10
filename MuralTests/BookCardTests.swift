import CoreGraphics
import Foundation
import ImageIO
import MuralKit
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Mural

/// O cartão de livro: o que a busca na loja entrega ao cartão (molde da capa, rascunho), a criação pela sessão (cria, desfaz, pasta,
/// repetido), o rótulo falado e a conta do tamanho da capa.
@Suite("Cartão de livro", .serialized)
@MainActor
struct BookCardTests {
    private var dom: BookSearchResult { FakeBookSearch.samples[0] }
    private var noCover: BookSearchResult { FakeBookSearch.samples[2] }

    // MARK: Resultado da busca → cartão

    @Test("O molde da capa nasce da capa pequena da loja e devolve a mesma imagem grande que a busca já baixou")
    func templateMatchesLargeCover() throws {
        let template = try #require(dom.artworkTemplate)
        #expect(template.hasSuffix("/{w}x{h}bb.{f}"))
        let draft = dom.appLinkDraft
        let book = try #require(draft.book)
        #expect(book.artworkURL(side: BookCoverLoader.coverSide) == dom.coverURL, "mesma chave no cache de capas")
    }

    @Test("Sem capa, ou com nome de arquivo fora do padrão da loja, não há molde")
    func noTemplate() throws {
        #expect(noCover.artworkTemplate == nil)
        let odd = BookSearchResult(
            id: 7, title: "X", author: nil, storeURL: try #require(URL(string: "https://books.apple.com/br/book/x/id7")),
            thumbnailURL: URL(string: "https://is1-ssl.mzstatic.com/image/thumb/a/b/cover.png"), coverURL: nil, summary: nil, genres: [],
            releaseYear: nil)
        #expect(odd.artworkTemplate == nil)
        let outside = BookSearchResult(
            id: 8, title: "Y", author: nil, storeURL: try #require(URL(string: "https://books.apple.com/br/book/y/id8")),
            thumbnailURL: URL(string: "https://exemplo.com/a/100x100bb.jpg"), coverURL: nil, summary: nil, genres: [], releaseYear: nil)
        #expect(outside.artworkTemplate == nil, "só imagem da loja")
    }

    @Test("O rascunho vira um cartão do Livros que sobrevive à gravação e à leitura")
    func draftRoundTrips() throws {
        let snapshot = dom.appLinkDraft.snapshot
        #expect(snapshot.app == .books && snapshot.displayName == "Dom Casmurro")
        #expect(snapshot.book?.author == "Machado de Assis" && snapshot.book?.storeID == "548161153")
        let decoded = try JSONDecoder().decode(AppLinkSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded == snapshot, "o endereço da loja é um link que o classificador reconhece como Livros")
        #expect(noCover.appLinkDraft.snapshot.book?.artworkTemplate == nil)
    }

    // MARK: Sessão

    private func makeSession(_ directory: URL) async throws -> BoardWindowSession {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Livros")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
        try #require(session.restorationPhase == .ready)
        return session
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralLivros-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test("Adicionar cria o cartão do Livros com autor e molde; desfazer o tira e refazer o devolve")
    func addAndUndo() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo

        undo.beginUndoGrouping()
        let message = session.addBook(dom, into: nil, at: nil)
        undo.endUndoGrouping()
        #expect(message == nil)
        let card = try #require(model.board.items.first { $0.appLink?.app == .books })
        #expect(card.title == "Dom Casmurro" && card.appLink?.book?.author == "Machado de Assis")
        #expect(card.appLink?.book?.artworkTemplate == dom.artworkTemplate)
        #expect(undo.undoActionName == "Adicionar Livros")

        undo.undo()
        #expect(model.item(id: card.id) == nil, "desfazer tira o cartão")
        undo.redo()
        #expect(model.item(id: card.id) != nil)
    }

    @Test("Na pasta aberta o cartão entra na pasta, e o mesmo livro não se repete lá, mas entra solto")
    func insideFolder() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        let folder = model.createFolder(named: "Leituras")
        #expect(session.addBook(dom, into: folder.id, at: nil) == nil)
        #expect(model.children(of: folder.id).compactMap(\.appLink).map(\.app) == [.books])
        #expect(session.addBook(dom, into: folder.id, at: nil) == "Este item já está no mural.")
        #expect(session.addBook(dom, into: nil, at: nil) == nil, "outra pasta, outro cartão")
    }

    @Test("Livro sem capa nem autor também vira cartão: nasce com o tecido")
    func withoutCover() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = try await makeSession(directory)
        let model = try #require(session.model)
        #expect(session.addBook(noCover, into: nil, at: nil) == nil)
        let book = try #require(model.board.items.compactMap(\.appLink).first?.book)
        #expect(book.artworkTemplate == nil && book.author == nil && book.storeID == "42")
    }

    // MARK: Cartão

    @Test("O rótulo falado: Livro, título e, quando o cartão guarda, o autor")
    func spokenLabel() {
        let store = BoardItem(kind: .appLink, title: "Dom Casmurro", appLink: dom.appLinkDraft.snapshot)
        #expect(CardAccessibilityValue.label(for: store) == "Livro, Dom Casmurro, de Machado de Assis")
        let anonymous = BoardItem(kind: .appLink, title: "Anônimo", appLink: noCover.appLinkDraft.snapshot)
        #expect(CardAccessibilityValue.label(for: anonymous) == "Livro, Anônimo")
        #expect(CardAccessibilityValue.label(for: BoardItem(kind: .book, title: "Meu EPUB")) == "Livro, Meu EPUB")
        let note = BoardItem(kind: .text, title: "Nota")
        #expect(CardAccessibilityValue.label(for: note) == "Nota", "os outros cartões seguem com o título")
    }

    @Test("A capa cabe no cartão sem esticar: 2:3, no máximo a largura ou dois terços da altura")
    func coverWidth() {
        #expect(BookCard.coverWidth(in: CGSize(width: 150, height: 225)) == 150)
        #expect(BookCard.coverWidth(in: CGSize(width: 240, height: 120)) == 80, "cartão deitado: a capa em pé cabe na altura")
        #expect(BookCard.coverWidth(in: CGSize(width: 60, height: 300)) == 60)
        #expect(BookCard.coverWidth(in: .zero) == 0)
    }

    @Test("O brilho não repete antes de 1 s do último")
    func glintCooldown() {
        let now = Date.now
        #expect(BookCard.shouldPlay(since: .distantPast, now: now))
        #expect(!BookCard.shouldPlay(since: now.addingTimeInterval(-0.4), now: now))
        #expect(BookCard.shouldPlay(since: now.addingTimeInterval(-1), now: now))
    }

    @Test("O brilho clareia uma faixa no meio do tempo e não mexe na capa no começo, no fim nem fora da faixa")
    func glintShader() throws {
        let size = CGSize(width: 150, height: 225)
        func pixel(_ progress: Float, at point: CGPoint) throws -> RenderedPixel {
            try RenderedPixel.read(
                Color(red: 0.2, green: 0.2, blue: 0.5)
                    .colorEffect(ShaderLibrary.default.muralBookGlint(.float2(size), .float(progress))),
                size: size, at: point)
        }
        let onBand = CGPoint(x: 75, y: 112)
        let rest = try pixel(0, at: onBand)
        let middle = try pixel(0.5, at: onBand)
        #expect(middle.red > rest.red + 0.08 && middle.blue > rest.blue + 0.04, "\(rest) → \(middle)")
        #expect(middle.red < rest.red + 0.2, "sutil: no máximo 16 % de branco")
        let offBand = try pixel(0.5, at: CGPoint(x: 10, y: 10))
        #expect(abs(offBand.red - rest.red) < 0.01, "fora da faixa a capa fica como está: \(offBand)")
        let end = try pixel(1, at: onBand)
        #expect(abs(end.red - rest.red) < 0.01, "no fim do tempo não sobra brilho: \(end)")
    }

    /// Quatro instantes do brilho sobre a capa de tecido, anexados ao resultado (a sandbox do app não deixa gravar em outra pasta).
    @Test("folha de contato do brilho")
    func glintContactSheet() throws {
        let size = CGSize(width: 150, height: 225)
        let sheet = HStack(spacing: 24) {
            ForEach([Float(0), 0.25, 0.5, 0.75], id: \.self) { progress in
                BookCoverView(title: "Dom Casmurro", author: "Machado de Assis")
                    .colorEffect(ShaderLibrary.default.muralBookGlint(.float2(size), .float(progress)))
            }
        }
        .padding(24)
        .background(Color(white: 0.94))
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        Attachment.record(data as Data, named: "brilho-0-25-50-75.png")
    }

    // MARK: Livro de arquivo

    private func epubFolder(in root: URL, cover: Data?) throws -> URL {
        let folder = root.appendingPathComponent("Livro.epub", isDirectory: true)
        let coverItem = cover == nil ? "" : #"<item id="capa" href="capa.png" media-type="image/png" properties="cover-image"/>"#
        var files: [String: Data] = [
            "mimetype": Data("application/epub+zip".utf8),
            "META-INF/container.xml": Data(
                """
                <?xml version="1.0"?>
                <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
                  <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
                </container>
                """.utf8),
            "OEBPS/content.opf": Data(
                """
                <?xml version="1.0"?>
                <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
                  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                    <dc:identifier id="uid">urn:uuid:1</dc:identifier><dc:title>Com Capa</dc:title><dc:language>pt-BR</dc:language>
                  </metadata>
                  <manifest><item id="c1" href="cap1.xhtml" media-type="application/xhtml+xml"/>\(coverItem)</manifest>
                  <spine><itemref idref="c1"/></spine>
                </package>
                """.utf8),
            "OEBPS/cap1.xhtml": Data("<html><body><p>Um</p></body></html>".utf8),
        ]
        if let cover { files["OEBPS/capa.png"] = cover }
        for (path, data) in files {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        return folder
    }

    @Test("A miniatura do livro de arquivo é a capa do próprio EPUB; sem capa, não há miniatura")
    func thumbnailFromEpubCover() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let png = try await FixtureMusicArtworkFetcher().fetchArtwork(at: try #require(URL(string: "https://exemplo.com/capa")))
        let importer = ItemImporter(itemsDirectory: root.appendingPathComponent("Items", isDirectory: true))
        let withCover = try importer.importBook(at: try epubFolder(in: root, cover: png))
        let url = try #require(importer.fileURL(for: withCover))
        let image = try #require(await ThumbnailLoader.cgImage(for: url, kind: .book, maxPixelSize: 32))
        #expect(max(image.width, image.height) <= 32 && image.width > 0)

        try FileManager.default.removeItem(at: root.appendingPathComponent("Livro.epub"))
        let bare = try importer.importBook(at: try epubFolder(in: root, cover: nil))
        let bareURL = try #require(importer.fileURL(for: bare))
        #expect(await ThumbnailLoader.cgImage(for: bareURL, kind: .book, maxPixelSize: 32) == nil)
    }
}
