import CoreGraphics
import Foundation
import MuralDiagram
import MuralKit
import Testing

@testable import Mural

@Suite("Diagramas na sessão do mural: desfazer e refazer")
@MainActor
struct DiagramSessionTests {
    private struct Fixture {
        let directory: URL
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager
    }

    private static let inkSuite = "MuralDiagramSessionTests"

    /// - Parameter withUnreadableDiagram: grava antes no `board.json` um diagrama com forma desconhecida (como uma versão futura).
    private func makeFixture(withUnreadableDiagram: Bool = false) async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralDiagrams-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Diagramas")
        if withUnreadableDiagram, case .saved(let id) = route {
            let store = BoardStore(directory: try await library.repository(for: route).packageURL(for: id))
            try store.save(Board(diagrams: [BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "futuro")]))]))
            let json = String(decoding: try Data(contentsOf: store.fileURL), as: UTF8.self)
            try Data(json.replacingOccurrences(of: "\"rectangle\"", with: "\"hexagon\"").utf8).write(to: store.fileURL)
        }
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
        #expect(session.restorationPhase == .ready)
        let model = try #require(session.model)
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo
        return Fixture(directory: directory, session: session, model: model, undo: undo)
    }

    private func grouped<Result>(_ fixture: Fixture, _ action: () -> Result) -> Result {
        fixture.undo.beginUndoGrouping()
        let result = action()
        fixture.undo.endUndoGrouping()
        return result
    }

    @Test("Criar, mover, redimensionar, editar e apagar: uma entrada de desfazer por ação, com o nome certo")
    func eachActionIsOneNamedUndoEntry() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let source = Diagram(nodes: [.init(id: "A", label: "A"), .init(id: "B", label: "B", x: 200)])

        // Criar.
        let created = grouped(fixture) { session.addDiagram(source, at: BoardPoint(x: 100, y: 100)) }
        #expect(created)
        let diagram = try #require(fixture.model.board.diagrams.first)
        #expect(fixture.undo.undoActionName == "Adicionar Diagrama")
        fixture.undo.undo()
        #expect(fixture.model.board.diagrams.isEmpty)
        #expect(!fixture.undo.canUndo, "uma entrada só por ação")
        fixture.undo.redo()
        #expect(fixture.model.board.diagrams.map(\.id) == [diagram.id])

        // Cada alteração: nome, uma entrada, e desfazer e refazer devolvem o estado.
        func expectChange(_ change: DiagramChange, name: String, _ edit: (inout BoardDiagram) -> Void) throws {
            let before = try #require(fixture.model.board.diagrams.first)
            var changed = before
            edit(&changed)
            grouped(fixture) { session.updateDiagram(changed, change: change) }
            #expect(fixture.model.board.diagrams.first == changed)
            #expect(fixture.undo.undoActionName == name)
            fixture.undo.undo()
            #expect(fixture.model.board.diagrams.first == before, "desfazer devolve o estado de antes")
            #expect(fixture.undo.redoActionName == name)
            fixture.undo.redo()
            #expect(fixture.model.board.diagrams.first == changed, "refazer devolve o de depois")
        }
        try expectChange(.move, name: "Mover Diagrama") { $0.position = BoardPoint(x: 300, y: 300) }
        try expectChange(.resize, name: "Redimensionar Diagrama") { $0.diagram.nodes[1].x = 400 }
        try expectChange(.edit, name: "Editar Diagrama") { $0.diagram.nodes[0].label = "Outro" }

        // Apagar.
        let beforeDelete = try #require(fixture.model.board.diagrams.first)
        grouped(fixture) { session.deleteDiagram(beforeDelete.id) }
        #expect(fixture.model.board.diagrams.isEmpty)
        #expect(fixture.undo.undoActionName == "Apagar Diagrama")
        fixture.undo.undo()
        #expect(fixture.model.board.diagrams == [beforeDelete])
        fixture.undo.redo()
        #expect(fixture.model.board.diagrams.isEmpty)
    }

    @Test("Diagrama ilegível: a janela não edita nem grava o mural até a pessoa remover o diagrama, e depois volta a editar")
    func unreadableDiagramKeepsTheWindowReadOnlyUntilDiscarded() async throws {
        let fixture = try await makeFixture(withUnreadableDiagram: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        #expect(fixture.model.unreadableDiagramCount == 1)
        #expect(fixture.model.isReadOnly && !session.canEdit && !session.canDraw, "a permissão do iCloud não tira a proteção")
        let source = Diagram(nodes: [.init(id: "B", label: "B")])
        #expect(!grouped(fixture) { session.addDiagram(source, at: BoardPoint(x: 10, y: 10)) })

        #expect(session.discardUnreadableDiagrams())
        #expect(!fixture.model.isReadOnly && session.canEdit && session.canDraw)
        #expect(grouped(fixture) { session.addDiagram(source, at: BoardPoint(x: 10, y: 10)) })
        #expect(!session.discardUnreadableDiagrams(), "não há mais o que remover")
    }

    @Test("Marcar o diagrama e apagar com ⌫ segue o padrão da ligação: sem foco próprio, com uma entrada de desfazer")
    func selectionAndDelete() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        #expect(!session.deleteSelectedDiagram(), "sem marcação, ⌫ segue para os cartões")
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let diagram = try #require(fixture.model.board.diagrams.first)
        session.selectDiagram(UUID())
        #expect(session.selectedDiagramID == nil, "id que não está no mural não é marcado")
        session.selectDiagram(diagram.id)
        #expect(session.selectedDiagramID == diagram.id)
        session.clearSelection()
        #expect(session.selectedDiagramID == nil, "Esc tira a marcação")

        session.selectDiagram(diagram.id)
        let deleted = grouped(fixture) { session.deleteSelectedDiagram() }
        #expect(deleted && fixture.model.board.diagrams.isEmpty && session.selectedDiagramID == nil)
        #expect(fixture.undo.undoActionName == "Apagar Diagrama")
        fixture.undo.undo()
        #expect(fixture.model.board.diagrams.map(\.id) == [diagram.id])
    }
}
