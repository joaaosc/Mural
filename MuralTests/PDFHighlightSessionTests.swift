import CoreGraphics
import Foundation
import MuralKit
import PDFKit
import Testing

@testable import Mural

/// Os destaques de um cartão de PDF pela sessão do mural: desfazer e refazer com o nome da ação, o teto com aviso e o arquivo
/// do PDF intacto.
@Suite("Destaques do PDF na sessão do mural")
@MainActor
struct PDFHighlightSessionTests {
    private struct Fixture {
        let directory: URL
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager
        let card: BoardItem
        let fileURL: URL
    }

    private static let inkSuite = "MuralPDFHighlightSessionTests"

    /// Um mural pronto, com o desfazer de uma janela de mentira e um cartão de PDF de duas páginas com texto de verdade.
    private func makeFixture() async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralHighlights-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Destaques")
        let inkDefaults = try #require(UserDefaults(suiteName: Self.inkSuite))
        inkDefaults.removePersistentDomain(forName: Self.inkSuite)
        let session = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: library), usesOnDeviceModel: false, inkDefaults: inkDefaults)
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let target = session.restoreTarget ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target, containerSize: metrics.containerSize, contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        let model = try #require(session.model)
        let document = try PDFReadingFixtures.document(pages: ["Primeira página com um trecho para marcar.", "Segunda página."])
        let data = try #require(document.dataRepresentation())
        let card = try #require(model.importData(data, fileExtension: "pdf", kind: .pdf, title: "Leitura"))
        let fileURL = try #require(model.fileURL(for: card))
        session.captureBoardIfNeeded()
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo
        return Fixture(directory: directory, session: session, model: model, undo: undo, card: card, fileURL: fileURL)
    }

    private func grouped(_ fixture: Fixture, _ action: () -> Void) {
        fixture.undo.beginUndoGrouping()
        action()
        fixture.undo.endUndoGrouping()
    }

    private func highlights(_ fixture: Fixture) -> [PDFHighlight] {
        fixture.model.item(id: fixture.card.id)?.highlights ?? []
    }

    private func marked(start: Int = 0, color: StickyColor = .yellow) -> PDFHighlight {
        PDFHighlight(page: 0, start: start, length: 8, color: color, text: "Primeira")
    }

    @Test("Destacar, mudar a cor e remover entram no desfazer com o nome da ação, e refazer devolve")
    func undoAndRedo() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let first = marked()

        grouped(fixture) { #expect(fixture.session.addHighlights([first], to: fixture.card.id)) }
        #expect(highlights(fixture).map(\.id) == [first.id])
        #expect(fixture.undo.undoActionName == "Destacar")
        fixture.undo.undo()
        #expect(highlights(fixture).isEmpty)
        fixture.undo.redo()
        #expect(highlights(fixture).map(\.id) == [first.id])

        grouped(fixture) { fixture.session.setHighlightColor(.blue, of: [first.id], in: fixture.card.id) }
        #expect(highlights(fixture).map(\.color) == [.blue])
        #expect(fixture.undo.undoActionName == "Mudar Cor do Destaque")
        fixture.undo.undo()
        #expect(highlights(fixture).map(\.color) == [.yellow])
        fixture.undo.redo()

        grouped(fixture) { fixture.session.removeHighlights([first.id], from: fixture.card.id) }
        #expect(highlights(fixture).isEmpty)
        #expect(fixture.undo.undoActionName == "Remover Destaque")
        fixture.undo.undo()
        #expect(highlights(fixture).map(\.color) == [.blue], "desfazer devolve o destaque com a cor que tinha")
    }

    @Test("Acrescentar e pintar os tocados é UMA ação: um desfazer devolve a lista e as cores de antes")
    func addingAndRecoloringIsASingleUndoStep() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let touched = marked()
        grouped(fixture) { #expect(fixture.session.addHighlights([touched], to: fixture.card.id)) }
        let rest = marked(start: 20, color: .blue)

        grouped(fixture) {
            #expect(fixture.session.addHighlights([rest], to: fixture.card.id, recoloring: [touched.id], as: .blue))
        }
        #expect(highlights(fixture).map(\.id) == [touched.id, rest.id])
        #expect(highlights(fixture).map(\.color) == [.blue, .blue])
        #expect(fixture.undo.undoActionName == "Destacar")

        fixture.undo.undo()
        #expect(highlights(fixture).map(\.id) == [touched.id], "o trecho novo saiu")
        #expect(highlights(fixture).map(\.color) == [.yellow], "e o antigo voltou à cor de antes, no mesmo passo")
        fixture.undo.redo()
        #expect(highlights(fixture).map(\.color) == [.blue, .blue])
    }

    @Test("Uma seleção sozinha com mais de 500 trechos tem aviso próprio, sem dizer que o PDF já tem 0")
    func oversizedSelectionHasItsOwnNotice() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let selection = (0..<(PDFHighlight.maximumCount + 1)).map { marked(start: $0) }

        var added = true
        grouped(fixture) { added = fixture.session.addHighlights(selection, to: fixture.card.id) }

        #expect(!added)
        #expect(highlights(fixture).isEmpty)
        let message = try #require(fixture.session.notice?.message)
        #expect(message.contains("\(PDFHighlight.maximumCount + 1)"))
        #expect(!message.contains("já tem"))
    }

    @Test("Passar do teto de 500 avisa e não marca nada")
    func ceilingWarnsInsteadOfFailingSilently() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let full = (0..<PDFHighlight.maximumCount).map { marked(start: $0) }
        #expect(fixture.model.setHighlights(full, for: fixture.card.id))
        #expect(fixture.session.notice == nil)

        var added = true
        grouped(fixture) { added = fixture.session.addHighlights([marked(start: 9_999)], to: fixture.card.id) }
        #expect(!added)
        #expect(highlights(fixture).count == PDFHighlight.maximumCount)
        #expect(fixture.session.notice?.title == "Limite de destaques")
        #expect(fixture.undo.undoActionName != "Destacar", "nada mudou, nada entra no desfazer")
    }

    @Test("Destacar e pintar não mexem no arquivo do PDF")
    func pdfFileStaysByteForByte() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = try Data(contentsOf: fixture.fileURL)

        let document = try #require(PDFDocument(url: fixture.fileURL))
        let page = try #require(document.page(at: 0))
        let range = (try #require(page.string) as NSString).range(of: "trecho para marcar")
        let selection = try #require(page.selection(for: range))
        let created = PDFHighlightGeometry.highlights(from: selection, in: document, color: .green)
        grouped(fixture) { #expect(fixture.session.addHighlights(created, to: fixture.card.id)) }
        let painter = PDFHighlightPainter()
        let entries = try #require(painter.apply(highlights(fixture), to: document))
        #expect(entries.map(\.isLocated) == [true])
        #expect(page.annotations.count == 1)
        painter.removeAll()
        fixture.undo.undo()
        await fixture.session.handleWindowWillClose()

        #expect(try Data(contentsOf: fixture.fileURL) == before)
    }
}
