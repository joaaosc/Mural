import CoreGraphics
import Foundation
import MuralDiagram
import MuralKit
import MuralSync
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
        /// O repositório do mural, para ler o `board.json` como a próxima abertura o leria.
        let repository: BoardRepository
        /// O `board.json` do mural no disco.
        let boardFile: URL
    }

    private static let inkSuite = "MuralDiagramSessionTests"

    /// - Parameters:
    ///   - withUnreadableDiagram: grava antes no `board.json` um diagrama com forma desconhecida (como uma versão futura), à frente
    ///     de `items` e `diagrams`, que continuam legíveis.
    private func makeFixture(
        withUnreadableDiagram: Bool = false, items: [BoardItem] = [], diagrams: [BoardDiagram] = []
    ) async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralDiagrams-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Diagramas")
        let inkDefaults = try #require(UserDefaults(suiteName: Self.inkSuite))
        inkDefaults.removePersistentDomain(forName: Self.inkSuite)
        let session = BoardWindowSession(
            route: route, registry: BoardSessionRegistry(library: library), inkDefaults: inkDefaults)
        let repository = try await library.repository(for: route)
        let boardFile = await repository.packageURL(for: session.boardID).appendingPathComponent("board.json")
        if withUnreadableDiagram {
            // Gravado pelo próprio repositório (o formato das datas é o dele), com a forma trocada só no primeiro diagrama.
            let unreadable = BoardDiagram(diagram: Diagram(nodes: [.init(id: "A", label: "futuro")]))
            try await repository.save(
                id: session.boardID, board: Board(items: items, diagrams: [unreadable] + diagrams), workspace: .default,
                manifest: BoardManifest(id: session.boardID, name: "Diagramas", contentRevision: 1))
            var json = String(decoding: try Data(contentsOf: boardFile), as: UTF8.self)
            json.replaceSubrange(try #require(json.range(of: "\"rectangle\"")), with: "\"hexagon\"")
            try Data(json.utf8).write(to: boardFile)
        }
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
        return Fixture(
            directory: directory, session: session, model: model, undo: undo, repository: repository, boardFile: boardFile)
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

    @Test("Diagrama ilegível: o que muda sozinho (frases curtas) não regrava o arquivo, que sairia sem o diagrama")
    func automaticChangesDoNotRewriteABoardWithAnUnreadableDiagram() async throws {
        let note = BoardItem(kind: .text, title: "Nota", text: "Primeira frase longa. Segunda frase longa.")
        let fixture = try await makeFixture(withUnreadableDiagram: true, items: [note])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = try Data(contentsOf: fixture.boardFile)

        // Uma mudança que não vem da pessoa: guarda frases curtas no cartão e captura o mural.
        let source = try #require(NoteFolding.source(of: note))
        #expect(fixture.model.setKeySentences(KeySentenceRecord(source: source, choices: [:]), for: note.id))
        fixture.session.captureBoardIfNeeded()
        await fixture.session.flushAndPrepareToLeave()
        #expect(try Data(contentsOf: fixture.boardFile) == before, "o arquivo continua com o diagrama que não foi lido")
    }

    @Test("Diagrama ilegível: o que chega do iCloud é recusado como gravação suspensa, e o arquivo fica intacto")
    func remoteChangesToABoardWithAnUnreadableDiagramAreRefusedAsSuspended() async throws {
        let fixture = try await makeFixture(withUnreadableDiagram: true)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let before = try Data(contentsOf: fixture.boardFile)
        let arrival = BoardItem(kind: .text, title: "Chegou", position: BoardPoint(x: 100, y: 100), text: "de lá")
        let received = ReceivedChanges(
            changes: RemoteBoardChanges(savedItems: [arrival]), previousBase: fixture.model.board, name: nil, previousBaseName: nil)

        // A recusa própria é o que faz o coordenador não buscar a zona inteira de novo a cada busca.
        await #expect(throws: BoardSyncHostError.persistenceSuspended) { try await fixture.session.applyRemote(received) }
        #expect(try Data(contentsOf: fixture.boardFile) == before)
        #expect(fixture.model.board.items.isEmpty)
    }

    @Test("Remover os diagramas ilegíveis grava logo: reaberto do disco, o mural vem sem aviso e com os diagramas legíveis")
    func discardingUnreadableDiagramsIsWrittenEvenWithReadableOnesLeft() async throws {
        let good = BoardDiagram(position: BoardPoint(x: 40, y: 40), diagram: Diagram(nodes: [.init(id: "G", label: "legível")]))
        let fixture = try await makeFixture(withUnreadableDiagram: true, diagrams: [good])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        #expect(fixture.model.board.diagrams.map(\.id) == [good.id] && fixture.model.unreadableDiagramCount == 1)

        #expect(fixture.session.discardUnreadableDiagrams())
        await fixture.session.flushAndPrepareToLeave()
        // Reaberto do disco, como na próxima abertura do app.
        let board = try #require(try await fixture.repository.load(fixture.session.boardID)?.snapshot.board)
        let reopened = BoardModel(
            board: board, store: BoardStore(directory: fixture.boardFile.deletingLastPathComponent()), persistence: .deferred)
        #expect(reopened.unreadableDiagramCount == 0 && reopened.lastError == nil, "sem o aviso do diagrama ilegível")
        #expect(board.diagrams.map(\.id) == [good.id], "os diagramas legíveis ficam")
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

    @Test("O diagrama marcado que sai do mural (menu Apagar, desfazer Adicionar) deixa de estar marcado e não volta marcado")
    func markingFollowsTheDiagram() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let diagram = try #require(fixture.model.board.diagrams.first)

        // O menu "Apagar Diagrama" apaga pelo id, sem passar pela marcação.
        session.selectDiagram(diagram.id)
        grouped(fixture) { session.deleteDiagram(diagram.id) }
        #expect(session.selectedDiagramID == nil, "o diagrama apagado pelo menu deixa de estar marcado")
        fixture.undo.undo()
        #expect(fixture.model.board.diagrams.map(\.id) == [diagram.id])
        #expect(session.selectedDiagramID == nil, "e não volta marcado com o desfazer")

        session.selectDiagram(diagram.id)
        fixture.undo.undo()
        #expect(fixture.model.board.diagrams.isEmpty, "desfazer Adicionar Diagrama o tira do mural")
        #expect(session.selectedDiagramID == nil, "e tira a marcação junto")
    }

    @Test("Diagrama marcado e depois um cartão marcado (⌘-clique ou retângulo): o diagrama sai da marcação e ⌫ não o apaga")
    func markingACardUnmarksTheDiagram() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let card = fixture.model.createNote()
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let diagram = try #require(fixture.model.board.diagrams.first)

        session.selectDiagram(diagram.id)
        session.toggleSelection(card.id)
        #expect(session.selectedDiagramID == nil, "a marcação é de um tipo por vez")
        #expect(session.currentSelection == [card.id])
        // Num grupo, como a tecla: apagar registra o desfazer, e o gerenciador do teste não agrupa sozinho.
        #expect(!grouped(fixture) { session.deleteSelectedDiagram() }, "⌫ segue para o cartão marcado")
        #expect(fixture.model.board.diagrams.map(\.id) == [diagram.id], "o diagrama continua no mural")

        session.clearSelection()
        session.selectDiagram(diagram.id)
        session.select([card.id])
        #expect(session.selectedDiagramID == nil, "o retângulo de Shift + arrastar também tira o diagrama da marcação")
    }

    @Test("Ligação marcada e depois um cartão marcado (⌘-clique ou retângulo): a ligação sai da marcação e ⌫ não a apaga")
    func markingACardUnmarksTheConnector() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let first = fixture.model.createNote()
        let second = fixture.model.createNote()
        let connector = try #require(grouped(fixture) { session.connect(from: first.id, to: second.id) })

        session.selectConnector(connector.id)
        session.toggleSelection(first.id)
        #expect(session.selectedConnectorID == nil, "a marcação é de um tipo por vez")
        // Num grupo, como a tecla: apagar registra o desfazer, e o gerenciador do teste não agrupa sozinho.
        #expect(!grouped(fixture) { session.deleteSelectedConnector() }, "⌫ segue para o cartão marcado")
        #expect(fixture.model.board.connectors.map(\.id) == [connector.id], "a ligação continua no mural")

        session.clearSelection()
        session.selectConnector(connector.id)
        session.select([second.id])
        #expect(session.selectedConnectorID == nil, "o retângulo de Shift + arrastar também tira a ligação da marcação")
    }

    @Test("Marcar o diagrama tira a marcação dos cartões e da ligação; marcar a ligação e o clique no fundo tiram a do diagrama")
    func markingTheDiagramIsExclusive() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let first = fixture.model.createNote()
        let second = fixture.model.createNote()
        let connector = try #require(grouped(fixture) { session.connect(from: first.id, to: second.id) })
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let diagram = try #require(fixture.model.board.diagrams.first)

        session.toggleSelection(first.id)
        session.selectConnector(connector.id)
        session.selectDiagram(diagram.id)
        #expect(session.selectedDiagramID == diagram.id)
        #expect(session.currentSelection.isEmpty && session.markingOrder.isEmpty, "os cartões marcados saem")
        #expect(session.selectedConnectorID == nil, "a ligação marcada sai")

        session.selectConnector(connector.id)
        #expect(session.selectedConnectorID == connector.id && session.selectedDiagramID == nil, "marcar a ligação tira o diagrama")

        session.selectDiagram(diagram.id)
        // O clique no fundo vazio do mural (`onBackgroundTap`).
        session.selectConnector(nil)
        #expect(session.selectedDiagramID == nil, "o clique no fundo tira a marcação do diagrama")
    }

    @Test("Diagrama apagado em outro Mac com a folha aberta: a folha acusa a falta e a edição entra como diagrama novo")
    func editedDiagramDeletedElsewhereCanBeInsertedAsNew() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let original = try #require(fixture.model.board.diagrams.first)
        let editing = DiagramEditing()
        #expect(!editing.isMissing(in: fixture.model.board), "sem folha aberta não há o que faltar")
        editing.item = original
        #expect(!editing.isMissing(in: fixture.model.board), "o diagrama está no mural")

        // Outro Mac apaga o diagrama e o mural recebe a mudança.
        #expect(fixture.model.deleteDiagram(id: original.id))
        #expect(editing.isMissing(in: fixture.model.board), "a folha aberta passa a acusar a falta")
        #expect(editing.item == original, "a edição não é descartada")

        // "Inserir como Novo Diagrama": o mesmo caminho do Duplicar, com o conteúdo editado.
        var edited = original
        edited.diagram = Diagram(nodes: [.init(id: "A", label: "A editado")])
        grouped(fixture) { session.duplicateDiagram(edited) }
        let inserted = try #require(fixture.model.board.diagrams.first)
        #expect(fixture.model.board.diagrams.count == 1)
        #expect(inserted.id != original.id, "é um diagrama novo")
        #expect(inserted.diagram == edited.diagram)
    }

    @Test("Salvar com a folha aberta mantém a posição que outro Mac deu ao diagrama enquanto isso")
    func savingKeepsThePositionChangedMeanwhile() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let original = try #require(fixture.model.board.diagrams.first)
        let editing = DiagramEditing()
        editing.item = original
        var written: [(BoardDiagram, DiagramChange)] = []
        let content = DiagramEditSheetContent(
            editing: editing, model: fixture.model, item: original, onUpdate: { written.append(($0, $1)) }, onInsertCopy: nil)

        // Com a folha aberta, outro Mac move o diagrama.
        var moved = original
        moved.position = BoardPoint(x: 300, y: 400)
        grouped(fixture) { session.updateDiagram(moved, change: .move) }

        // A pessoa edita e salva: a folha entrega ao mural o diagrama de agora com o conteúdo editado.
        let edited = Diagram(nodes: [.init(id: "A", label: "A editado")])
        #expect(content.save(DiagramEditorSheet.edited(content.sheetItem, with: edited)))
        let result = try #require(written.first)
        #expect(result.1 == .edit)
        #expect(result.0.id == original.id)
        #expect(result.0.position == BoardPoint(x: 300, y: 400), "a posição nova não é desfeita pelo Salvar")
        #expect(result.0.diagram == edited)
    }

    @Test("Inserir como novo, com o diagrama apagado: o mural ganha um diagrama com o conteúdo editado, e só leitura recusa")
    func insertAsNewAgainstTheModel() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let original = try #require(fixture.model.board.diagrams.first)
        let editing = DiagramEditing()
        editing.item = original
        let content = DiagramEditSheetContent(
            editing: editing, model: fixture.model, item: original, onUpdate: nil, onInsertCopy: session.diagramDuplicateAction)
        #expect(fixture.model.deleteDiagram(id: original.id), "outro Mac apaga o diagrama")

        let edited = DiagramEditorSheet.edited(content.sheetItem, with: Diagram(nodes: [.init(id: "A", label: "A editado")]))
        fixture.undo.beginUndoGrouping()
        #expect(content.insertAsNew(edited), "o mural aceitou o diagrama novo")
        fixture.undo.endUndoGrouping()
        let inserted = try #require(fixture.model.board.diagrams.first)
        #expect(fixture.model.board.diagrams.count == 1 && inserted.id != original.id)
        #expect(inserted.diagram == edited.diagram)

        fixture.model.isReadOnly = true
        #expect(!content.insertAsNew(edited), "mural só leitura não ganha diagrama: a folha avisa em vez de fechar")
    }

    @Test("Duplicar desloca 40 pt; inserir o diagrama apagado entra onde estava, com o mesmo tamanho e o nome \"Inserir Diagrama\"")
    func duplicateShiftsButReturningDoesNot() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let source = Diagram(nodes: [.init(id: "A", label: "A"), .init(id: "B", label: "B", x: 200)])
        grouped(fixture) { _ = session.addDiagram(source, at: BoardPoint(x: 120, y: 80)) }
        let original = try #require(fixture.model.board.diagrams.first)

        // Duplicar um diagrama que está no mural: cópia deslocada, "Duplicar Diagrama".
        grouped(fixture) { session.duplicateDiagram(original) }
        let copy = try #require(fixture.model.board.diagrams.first { $0.id != original.id })
        #expect(copy.position == BoardPoint(x: 160, y: 120))
        #expect(fixture.undo.undoActionName == "Duplicar Diagrama")

        // Outro Mac apaga o original; a folha o devolve com o conteúdo editado.
        #expect(fixture.model.deleteDiagram(id: original.id))
        var edited = original
        edited.diagram = Diagram(nodes: [.init(id: "A", label: "A"), .init(id: "B", label: "B", x: 400)])
        grouped(fixture) { session.duplicateDiagram(edited) }
        let returned = try #require(fixture.model.board.diagrams.first { $0.id != copy.id })
        #expect(returned.id != original.id)
        #expect(returned.position == original.position, "volta onde estava, sem o deslocamento da cópia")
        #expect(returned.diagram.extent == edited.diagram.extent, "o tamanho é o do diagrama editado")
        #expect(fixture.undo.undoActionName == "Inserir Diagrama")
    }

    @Test("Mover o diagrama sem arrastar grava pela sessão como \"Mover Diagrama\"; sem permissão de edição o mural fica como estava")
    func nudgeThroughTheSession() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        grouped(fixture) { _ = session.addDiagram(Diagram(nodes: [.init(id: "A", label: "A")]), at: BoardPoint(x: 10, y: 10)) }
        let original = try #require(fixture.model.board.diagrams.first)
        let step = NudgeDirection.right.offset(step: NudgeDirection.accessibilityStep)

        // Sem `onUpdate` (mural só leitura) o item não grava nada.
        DiagramCanvasItem(item: original, coordinateSpace: "teste", onUpdate: nil, onDelete: nil).nudge(by: step)
        #expect(fixture.model.board.diagrams.first?.position == original.position)
        #expect(!fixture.undo.canUndo || fixture.undo.undoActionName != "Mover Diagrama")

        // Com a ação da sessão, a mesma chamada move o diagrama e entra no desfazer.
        let editable = DiagramCanvasItem(
            item: original, coordinateSpace: "teste", onUpdate: session.diagramUpdateAction, onDelete: nil)
        grouped(fixture) { editable.nudge(by: step) }
        #expect(fixture.model.board.diagrams.first?.position == BoardPoint(x: 50, y: 10))
        #expect(fixture.undo.undoActionName == "Mover Diagrama")
        fixture.undo.undo()
        #expect(fixture.model.board.diagrams.first?.position == original.position)
    }
}
