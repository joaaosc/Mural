import CoreGraphics
import CoreText
import Foundation
import MuralKit
import MuralSearch
import Testing

@testable import Mural

/// Abrir um resultado que veio do texto de um PDF: a página do PDF abre e deixa o pedido da busca interna (página e termo).
@Suite("Resultado do texto de um PDF")
@MainActor
struct SearchPDFRevealTests {
    private func writePDF(_ pages: [String], to url: URL) {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        for text in pages {
            context.beginPDFPage(nil)
            let attributed = NSAttributedString(string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
            context.textPosition = CGPoint(x: 36, y: 700)
            CTLineDraw(CTLineCreateWithAttributedString(attributed), context)
            context.endPDFPage()
        }
        context.closePDF()
    }

    /// Faz o papel do canvas na tela (como em `SearchRevealTests`).
    private func finishRestoration(_ session: BoardWindowSession) {
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let reached = CanvasScrollMetrics(
            contentOffset: session.zoom.scrollRequest?.point ?? .zero,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
    }

    @Test("Abrir o achado de um PDF abre a página dele e publica a página e o termo da busca interna")
    func openingAPDFHitPublishesTheInternalSearch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("SearchPDF-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Manuais")
        var snapshot = try #require(try await library.open(route))
        let folder = BoardItem(kind: .folder, title: "Casa")
        let pdf = BoardItem(kind: .pdf, title: "Aspirador", parentID: folder.id, fileName: "\(UUID().uuidString).pdf")
        let items = try await library.repository(for: route).packageURL(for: snapshot.manifest.id)
            .appendingPathComponent("Items", isDirectory: true)
        try FileManager.default.createDirectory(at: items, withIntermediateDirectories: true)
        writePDF(["capa do manual", "a garantia cobre defeitos"], to: items.appendingPathComponent(try #require(pdf.fileName)))
        snapshot.board = Board(items: [folder, pdf])
        snapshot.manifest.contentRevision += 1
        try await library.repository(for: route).save(snapshot)

        let tabs = MuralTabs(registry: BoardSessionRegistry(library: library))
        let search = LibrarySearchModel(
            library: library, documentCache: DocumentTextCache(directory: directory.appendingPathComponent("cache")))
        await search.refresh(entries: try await library.listSaved(), tabs: tabs)
        search.query = "garantia"
        for _ in 0..<100 where search.results?.groups.first?.hits.first?.location == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let hit = try #require(search.results?.groups.first?.hits.first)
        #expect(hit.location?.index == 1)

        search.open(hit, tabs: tabs)
        let session = try #require(tabs.selected?.session)
        for _ in 0..<100 where session.restorationPhase != .awaitingLayout { try await Task.sleep(for: .milliseconds(20)) }
        #expect(search.pendingPDFSearch == nil)
        finishRestoration(session)
        for _ in 0..<100 where search.pendingPDFSearch == nil { try await Task.sleep(for: .milliseconds(20)) }

        let request = try #require(search.pendingPDFSearch)
        #expect(request.itemID == pdf.id)
        #expect(request.pageIndex == 1)
        #expect(request.term == "garantia")
        #expect(session.path == [.collection(folder.id), .item(pdf.id)])
        search.consumePDFSearch(request.id &+ 1)
        #expect(search.pendingPDFSearch == request)
        search.consumePDFSearch(request.id)
        #expect(search.pendingPDFSearch == nil)
        await tabs.closeAll()
    }
}
