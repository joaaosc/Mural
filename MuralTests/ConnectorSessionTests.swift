import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Ligações entre cartões na sessão do mural")
@MainActor
struct ConnectorSessionTests {
    /// Um mural pronto, com o desfazer de uma janela de mentira, dois cartões soltos e uma pasta com um cartão dentro.
    private struct Fixture {
        let directory: URL
        let session: BoardWindowSession
        let model: BoardModel
        let undo: UndoManager
        let first: BoardItem
        let second: BoardItem
        let folder: BoardItem
        let inner: BoardItem
    }

    private static let inkSuite = "MuralConnectorSessionTests"

    private func makeFixture() async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralConnectors-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Ligações")
        // Preferências da caixa de ferramentas numa suíte só destes testes, para não gravar nada nas do app.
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
        let first = try #require(model.importText("Primeiro", as: .text))
        let second = model.createSticky()
        let folder = model.createFolder(named: "Pasta")
        let inner = model.createSticky(into: folder.id)
        session.captureBoardIfNeeded()
        let undo = UndoManager()
        // Cada ação do teste é um grupo, como um evento da interface.
        undo.groupsByEvent = false
        session.undoManager = undo
        return Fixture(
            directory: directory, session: session, model: model, undo: undo, first: first, second: second, folder: folder,
            inner: inner)
    }

    /// Faz a ação num grupo de desfazer, como um evento da interface.
    private func grouped<Result>(_ fixture: Fixture, _ action: () -> Result) -> Result {
        fixture.undo.beginUndoGrouping()
        let result = action()
        fixture.undo.endUndoGrouping()
        return result
    }

    /// Liga o primeiro cartão ao segundo pela sessão, como o gesto da ferramenta.
    private func connect(_ fixture: Fixture, to target: UUID? = nil) throws -> BoardConnector {
        try #require(grouped(fixture) { fixture.session.connect(from: fixture.first.id, to: target ?? fixture.second.id) })
    }

    /// Depois da ação num grupo: desfazer devolve as ligações de antes, refazer as de depois, sempre com o mesmo nome no menu.
    private func expectRoundTrip(
        _ fixture: Fixture, named name: String, sourceLocation: SourceLocation = #_sourceLocation, _ action: () -> Void
    ) {
        let before = fixture.model.board.connectors
        grouped(fixture, action)
        let after = fixture.model.board.connectors
        #expect(after != before, "a ação mudou as ligações", sourceLocation: sourceLocation)
        #expect(fixture.undo.undoActionName == name, sourceLocation: sourceLocation)
        fixture.undo.undo()
        #expect(fixture.model.board.connectors == before, "desfazer devolve as ligações de antes", sourceLocation: sourceLocation)
        #expect(fixture.undo.redoActionName == name, sourceLocation: sourceLocation)
        fixture.undo.redo()
        #expect(fixture.model.board.connectors == after, "refazer devolve as de depois", sourceLocation: sourceLocation)
    }

    @Test("Ligar dois cartões cria uma seta que chega no segundo; desfazer a tira e refazer a devolve com o mesmo id")
    func connectRoundTrip() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let items = fixture.model.board.items
        let connector = try connect(fixture)
        #expect(fixture.model.board.connectors == [connector])
        #expect(connector.from == fixture.first.id && connector.to == fixture.second.id && connector.head == .end)
        #expect(fixture.undo.undoActionName == "Ligar Cartões")

        fixture.undo.undo()
        #expect(fixture.model.board.connectors.isEmpty)
        #expect(fixture.model.board.items == items, "desfazer a ligação não mexe nos cartões")
        fixture.undo.redo()
        #expect(fixture.model.board.connectors == [connector])
    }

    @Test("Ligar de novo no mesmo sentido não cria outra ligação nem entra no desfazer")
    func connectingTheSameDirectionAgainIsRefused() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let connector = try connect(fixture)
        fixture.undo.removeAllActions()
        // Fora de um grupo, como em `inkReadOnly`: um grupo vazio já contaria como algo a desfazer.
        let again = fixture.session.connect(from: fixture.first.id, to: fixture.second.id)
        #expect(again == nil)
        #expect(fixture.model.board.connectors == [connector])
        #expect(fixture.model.lastError == "Estes cartões já estão ligados neste sentido.")
        #expect(!fixture.undo.canUndo)
    }

    @Test("Ligar de volta cria B→A junto com A→B; inverter uma delas é recusado com aviso; desfazer e refazer valem")
    func connectingBackAndReverseRefused() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let forward = try connect(fixture)
        let back = try #require(
            grouped(fixture) { fixture.session.connect(from: fixture.second.id, to: fixture.first.id) })
        #expect(fixture.model.board.connectors == [forward, back])
        #expect(!fixture.session.canReverseConnector(id: forward.id))

        fixture.undo.removeAllActions()
        fixture.model.lastError = nil
        fixture.session.reverseConnector(id: forward.id)
        #expect(fixture.model.board.connectors == [forward, back])
        #expect(fixture.model.lastError == "Já existe uma ligação neste sentido entre estes cartões.")
        #expect(!fixture.undo.canUndo)

        grouped(fixture) { fixture.session.deleteConnector(id: back.id) }
        #expect(fixture.session.canReverseConnector(id: forward.id), "sem a contrária, inverter volta a valer")
        fixture.undo.undo()
        #expect(fixture.model.board.connectors == [forward, back])
        fixture.undo.redo()
        #expect(fixture.model.board.connectors == [forward])
    }

    @Test("Apagar um cartão ligado leva a ligação, e desfazer devolve os dois de uma vez")
    func deletingACardTakesItsConnector() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let connector = try connect(fixture)
        grouped(fixture) { fixture.session.delete(fixture.first.id) }
        #expect(fixture.model.item(id: fixture.first.id) == nil)
        #expect(fixture.model.board.connectors.isEmpty)
        #expect(fixture.undo.undoActionName == "Apagar Cartão")

        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.first.id) != nil)
        #expect(fixture.model.board.connectors == [connector])
        fixture.undo.redo()
        #expect(fixture.model.item(id: fixture.first.id) == nil)
        #expect(fixture.model.board.connectors.isEmpty)
    }

    @Test("Apagar uma pasta com um cartão ligado dentro leva a ligação, e desfazer a devolve com a pasta")
    func deletingAFolderTakesTheConnectorsInside() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let connector = try connect(fixture, to: fixture.inner.id)
        fixture.session.select([fixture.folder.id])
        grouped(fixture) { fixture.session.deleteSelection() }
        #expect(fixture.model.item(id: fixture.inner.id) == nil)
        #expect(fixture.model.board.connectors.isEmpty)

        fixture.undo.undo()
        #expect(fixture.model.item(id: fixture.inner.id)?.parentID == fixture.folder.id)
        #expect(fixture.model.board.connectors == [connector])
    }

    @Test("Inverter, mudar a ponta, mudar a cor e apagar a ligação entram no desfazer, cada um com o seu nome")
    func changesRoundTrip() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let connector = try connect(fixture)
        let red = InkColor(red: 230, green: 40, blue: 40)

        expectRoundTrip(fixture, named: "Inverter Ligação") { fixture.session.reverseConnector(id: connector.id) }
        #expect(fixture.model.board.connector(id: connector.id)?.to == fixture.first.id)
        expectRoundTrip(fixture, named: "Mudar Ponta da Ligação") { fixture.session.setConnectorHead(.both, id: connector.id) }
        expectRoundTrip(fixture, named: "Mudar Ponta da Ligação") {
            fixture.session.setConnectorHead(BoardConnector.Head.none, id: connector.id)
        }
        expectRoundTrip(fixture, named: "Mudar Cor da Ligação") { fixture.session.setConnectorColor(red, id: connector.id) }
        #expect(fixture.model.board.connector(id: connector.id)?.color == red)
        expectRoundTrip(fixture, named: "Mudar Cor da Ligação") { fixture.session.setConnectorColor(nil, id: connector.id) }
        expectRoundTrip(fixture, named: "Apagar Ligação") { fixture.session.deleteConnector(id: connector.id) }
        #expect(fixture.model.board.connectors.isEmpty)

        // O que já estava assim não muda nada nem ocupa o desfazer.
        fixture.undo.undo()
        fixture.undo.removeAllActions()
        let current = try #require(fixture.model.board.connector(id: connector.id))
        fixture.session.setConnectorHead(current.head, id: connector.id)
        fixture.session.setConnectorColor(current.color, id: connector.id)
        #expect(!fixture.undo.canUndo)
    }

    @Test("Num mural só para ver nada se liga nem muda, e nada entra no desfazer")
    func readOnlyRefuses() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let connector = try connect(fixture)
        fixture.undo.removeAllActions()
        fixture.model.isReadOnly = true
        #expect(!fixture.session.canConnect)
        // Fora de um grupo, como em `inkReadOnly`: um grupo vazio já contaria como algo a desfazer.
        let refused = fixture.session.connect(from: fixture.second.id, to: fixture.folder.id)
        #expect(refused == nil)
        fixture.session.reverseConnector(id: connector.id)
        fixture.session.setConnectorHead(.both, id: connector.id)
        fixture.session.setConnectorColor(InkColor.black, id: connector.id)
        fixture.session.deleteConnector(id: connector.id)
        #expect(fixture.model.board.connectors == [connector])
        #expect(!fixture.undo.canUndo)
    }

    @Test("A ferramenta Ligar Cartões liga só no mural, tira a marcação e não liga num mural só para ver")
    func connectTool() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        session.toggleSelection(fixture.first.id)
        session.selectConnectTool()
        #expect(session.ink.isConnecting)
        #expect(session.currentSelection.isEmpty, "ligar e marcar disputariam o mesmo clique")
        #expect(InkWording.announcement(for: session.ink.mode) == "Ferramenta Ligar Cartões ligada")

        session.setNavigation(path: [.collection(fixture.folder.id)], filter: nil)
        #expect(!session.ink.isActive, "abrir uma pasta desliga a ferramenta")
        session.selectConnectTool()
        #expect(!session.ink.isActive, "e dentro da pasta ela não liga")
        session.setNavigation(path: [], filter: nil)

        fixture.model.isReadOnly = true
        session.selectConnectTool()
        #expect(!session.ink.isActive)
    }

    @Test("Ligar Marcados liga do primeiro cartão marcado ao segundo; sem dois marcados não vale")
    func connectMarked() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        session.toggleSelection(fixture.second.id)
        #expect(session.markedPairToConnect == nil, "um só marcado")
        session.toggleSelection(fixture.first.id)
        #expect(session.markedPairToConnect?.from == fixture.second.id)
        #expect(session.markedPairToConnect?.to == fixture.first.id)
        grouped(fixture) { session.connectMarked() }
        let connector = try #require(fixture.model.board.connectors.first)
        #expect(connector.from == fixture.second.id && connector.to == fixture.first.id)
        #expect(fixture.undo.undoActionName == "Ligar Cartões")

        // Pelo retângulo não há ordem de clique: sai do que veio antes no mural.
        session.clearSelection()
        session.select([fixture.folder.id, fixture.first.id])
        #expect(session.markedPairToConnect?.from == fixture.first.id)
        #expect(session.markedPairToConnect?.to == fixture.folder.id)
        session.toggleSelection(fixture.second.id)
        #expect(session.markedPairToConnect == nil, "três marcados")
    }

    @Test("A ligação marcada sai da marcação ao trocar de nível, ao sair do mural e com Esc; ⌫ apaga a marcada")
    func selectionFollowsTheConnector() async throws {
        let fixture = try await makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let session = fixture.session
        let connector = try connect(fixture)

        session.selectConnector(connector.id)
        #expect(session.selectedConnectorID == connector.id)
        session.setNavigation(path: [.collection(fixture.folder.id)], filter: nil)
        #expect(session.selectedConnectorID == nil, "abrir uma pasta tira a marcação")
        session.selectConnector(connector.id)
        #expect(session.selectedConnectorID == nil, "dentro da pasta as ligações não aparecem e não se marcam")
        session.setNavigation(path: [], filter: nil)

        session.selectConnector(connector.id)
        grouped(fixture) { session.delete(fixture.first.id) }
        #expect(session.selectedConnectorID == nil, "a ligação que saiu com o cartão deixa de estar marcada")
        fixture.undo.undo()
        #expect(fixture.model.board.connectors == [connector])
        #expect(session.selectedConnectorID == nil, "e não volta marcada com o desfazer")

        session.selectConnector(connector.id)
        session.clearSelection()
        #expect(session.selectedConnectorID == nil, "Esc tira a marcação")

        session.selectConnector(connector.id)
        let deleted = grouped(fixture) { session.deleteSelectedConnector() }
        #expect(deleted)
        #expect(fixture.model.board.connectors.isEmpty)
        #expect(session.selectedConnectorID == nil)
        #expect(fixture.undo.undoActionName == "Apagar Ligação")
        #expect(!session.deleteSelectedConnector(), "sem ligação marcada, ⌫ segue para os cartões")
    }
}
