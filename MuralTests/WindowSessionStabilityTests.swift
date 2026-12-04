import AppKit
import CoreGraphics
import Foundation
import MuralKit
import PDFKit
import SwiftUI
import Testing

@testable import Mural

/// Regressões de estabilidade do adaptador da janela: tokens que sobrevivem ao
/// autosave, restauração que nunca prende o canvas, janela fechada que não grava e
/// gravação do canvas fora do caminho de cada quadro.
@Suite("Estabilidade da sessão da janela")
@MainActor
struct WindowSessionStabilityTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralStability-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private let viewport = CGSize(width: 900, height: 700)
    private let contentSize = CGSize(width: 12_000, height: 12_000)

    private func metrics(offset: CGPoint, viewport: CGSize? = nil) -> CanvasScrollMetrics {
        CanvasScrollMetrics(contentOffset: offset, containerSize: viewport ?? self.viewport, contentSize: contentSize)
    }

    private func drive(_ session: BoardWindowSession, _ metrics: CanvasScrollMetrics) {
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
    }

    private func makeReady(_ session: BoardWindowSession) async {
        await session.load()
        for _ in 0..<3 where session.restorationPhase != .ready {
            drive(session, metrics(offset: CanvasZoom.origin))
        }
        #expect(session.restorationPhase == .ready)
    }

    @Test("O token de leitura continua válido depois de um autosave")
    func readingTokenSurvivesAutosave() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Leitura"), registry: BoardSessionRegistry(library: library))
        await makeReady(session)
        let item = try #require(session.model?.importText("texto longo"))
        let token = session.readingPresentationToken(for: item.id)
        let savedGeneration = session.generation

        session.captureBoardIfNeeded()
        await session.flushAndPrepareToLeave()
        #expect(session.generation != savedGeneration, "o autosave deveria avançar a geração do domínio")

        #expect(session.acceptsReadingPresentation(token))
        session.recordReadingPosition(.item(itemID: item.id, visibleContentY: 480), token: token)
        #expect(session.readingPosition(for: item.id) == .item(itemID: item.id, visibleContentY: 480))
    }

    @Test("A restauração do canvas termina mesmo com um autosave no meio")
    func canvasRestorationCompletesAcrossAutosave() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Canvas"), registry: BoardSessionRegistry(library: library))
        await session.load()
        #expect(session.restorationPhase == .awaitingLayout)

        // Colar durante a restauração grava conteúdo e avança a geração do domínio.
        _ = session.model?.importText("colado durante a restauração")
        session.captureBoardIfNeeded()
        await session.flushAndPrepareToLeave()

        drive(session, metrics(offset: CanvasZoom.origin))
        drive(session, metrics(offset: try #require(session.restoreTarget)))
        #expect(session.restorationPhase == .ready)
    }

    @Test("O watchdog libera o canvas quando a posição salva é inalcançável")
    func watchdogReleasesUnreachableRestoration() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Inalcançável"), registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .milliseconds(50)
        await session.load()
        // O ScrollView nunca chega ao alvo (origem): o offset fica preso longe dele.
        drive(session, metrics(offset: CGPoint(x: 500, y: 500)))
        #expect(session.restorationPhase == .applyingPosition)
        drive(session, metrics(offset: CGPoint(x: 500, y: 500)))
        await waitUntil("o watchdog liberar o canvas") { session.restorationPhase == .ready }
    }

    @Test("Rolar com o canvas pronto não grava a cada quadro; resize grava uma vez")
    func readyCanvasRecordsOnlyOnResize() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Rolagem"), registry: BoardSessionRegistry(library: library))
        await makeReady(session)
        let before = session.workspace

        for step in 1...20 {
            drive(session, metrics(offset: CGPoint(x: Double(step) * 10, y: Double(step) * 7)))
        }
        #expect(session.workspace == before, "a rolagem não pode gravar o workspace a cada quadro")

        drive(session, metrics(offset: CGPoint(x: 200, y: 140), viewport: CGSize(width: 1_200, height: 800)))
        await waitUntil("o resize gravar o centro visível") { session.workspace.canvas != before.canvas }
    }

    @Test("Depois de fechada, a janela não grava mais nada")
    func closedWindowDoesNotWrite() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Fechada")
        let registry = BoardSessionRegistry(library: library)
        let session = BoardWindowSession(route: route, registry: registry)
        await makeReady(session)
        _ = session.model?.importText("antes de fechar")
        session.captureBoardIfNeeded()

        await session.handleWindowWillClose()
        #expect(session.isClosed)
        #expect(await registry.session(for: session.boardID) == nil)

        _ = session.model?.importText("depois de fechar")
        session.captureBoardIfNeeded()
        session.recordCanvas(CanvasWorkspaceState(confirmedZoom: 2))
        await session.flushAndPrepareToLeave()
        try await Task.sleep(for: .milliseconds(400))

        let titles = try #require(try await library.open(route)).board.items.map(\.title)
        #expect(titles.contains { $0.contains("antes de fechar") })
        #expect(!titles.contains { $0.contains("depois de fechar") })
    }

    @Test("Fechar uma janela enquanto outra reabre o mesmo mural não derruba a sessão")
    func fastReopenKeepsSharedSessionAlive() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Reabrir")
        let registry = BoardSessionRegistry(library: library)
        let closing = BoardWindowSession(route: route, registry: registry)
        let reopening = BoardWindowSession(route: route, registry: registry)
        await makeReady(closing)
        await makeReady(reopening)
        #expect(closing.domainSession === reopening.domainSession)

        await closing.handleWindowWillClose()
        #expect(await registry.session(for: reopening.boardID) === reopening.domainSession)

        _ = reopening.model?.importText("gravado pela janela nova")
        reopening.captureBoardIfNeeded()
        await reopening.flushAndPrepareToLeave()
        #expect(reopening.isDirty == false)
        #expect(try #require(try await library.open(route)).board.items.contains { $0.title.contains("janela nova") })
    }

    @Test("Colar grava fora do Main Actor e o cartão entra no mural; janela fechada descarta")
    func pastedContentIsPreparedThenCommitted() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Colar")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await makeReady(session)
        let model = try #require(session.model)

        await session.importPasted(
            .data(Data([1, 2, 3]), fileExtension: "png", kind: .image, title: "Imagem colada"), into: nil,
            animation: nil)
        let pasted = try #require(model.board.items.first { $0.title == "Imagem colada" })
        let pastedFile = try #require(model.fileURL(for: pasted))
        #expect(FileManager.default.fileExists(atPath: pastedFile.path))

        await session.handleWindowWillClose()
        let itemsDirectory = pastedFile.deletingLastPathComponent()
        let before = try FileManager.default.contentsOfDirectory(atPath: itemsDirectory.path).count
        await session.importPasted(
            .data(Data([4, 5]), fileExtension: "pdf", kind: .pdf, title: "Depois de fechar"), into: nil,
            animation: nil)
        #expect(!model.board.items.contains { $0.title == "Depois de fechar" })
        #expect(try FileManager.default.contentsOfDirectory(atPath: itemsDirectory.path).count == before)
    }

    @Test("O PDF abre em segundo plano e chega à view")
    func pdfDocumentLoadsInBackground() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("doc.pdf")
        let document = PDFDocument()
        let page = try #require(PDFPage(image: NSImage(size: CGSize(width: 200, height: 300), flipped: false) { _ in true }))
        document.insert(page, at: 0)
        #expect(document.write(to: url))

        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 400, height: 500))
        let coordinator = PDFKitView.Coordinator(itemID: UUID(), url: url, session: nil, onLoadStateChange: { _ in })
        coordinator.loadDocument(at: url, into: view)
        coordinator.install(on: view)
        for _ in 0..<100 where view.document == nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(view.document?.pageCount == 1)
        coordinator.invalidate()
    }

    @Test("Renomear pela janela não volta ao nome antigo no autosave seguinte")
    func renameSurvivesLaterAutosave() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Antigo")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await makeReady(session)

        await session.rename(to: "Novo nome")
        #expect(session.title == "Novo nome")
        _ = session.model?.importText("depois de renomear")
        session.captureBoardIfNeeded()
        await session.flushAndPrepareToLeave()

        #expect(try await library.open(route)?.manifest.name == "Novo nome")
    }

    @Test("Aba que sai e volta: pausar grava a posição, escondida não grava nada e retomar volta ao mesmo ponto")
    func suspendAndResumeRestoresCanvas() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Abas"), registry: BoardSessionRegistry(library: library))
        await makeReady(session)
        let model = session.model
        drive(session, metrics(offset: CGPoint(x: CanvasZoom.origin.x + 800, y: CanvasZoom.origin.y + 600)))

        session.suspendPresentation()
        #expect(session.restorationPhase == .loading)
        let saved = try #require(session.workspace.canvas.logicalCenter, "pausar grava onde o mural estava")
        session.recordCanvas(CanvasWorkspaceState(logicalCenter: BoardPoint(x: 1, y: 1)))
        #expect(session.workspace.canvas.logicalCenter == saved, "escondida, a aba não grava posição")

        let generation = session.presentationGeneration
        session.resumePresentation()
        #expect(session.model === model, "voltar não recarrega o mural")
        #expect(session.presentationGeneration == generation &+ 1)
        #expect(session.restorationPhase == .awaitingLayout)

        // O canvas recriado começa na origem e é levado de volta ao ponto gravado.
        drive(session, metrics(offset: CanvasZoom.origin))
        let target = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: saved.x, y: saved.y), zoom: session.zoom.zoom, origin: CanvasZoom.origin, in: metrics(offset: .zero))
        drive(session, metrics(offset: target))
        #expect(session.restorationPhase == .ready)
        await session.handleWindowWillClose()
    }

    @Test("Aba que volta com o canvas já no ponto gravado: uma geometria no alvo basta, sem esperar o watchdog")
    func resumeWithCanvasAlreadyAtTargetIsReadyWithoutWatchdog() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Alvo"), registry: BoardSessionRegistry(library: library))
        // Longo de propósito: se o canvas ficar pronto, foi pela geometria, e não pelo watchdog.
        session.restorationTimeout = .seconds(60)
        await makeReady(session)
        drive(session, metrics(offset: CGPoint(x: CanvasZoom.origin.x + 800, y: CanvasZoom.origin.y + 600)))
        session.suspendPresentation()
        let saved = try #require(session.workspace.canvas.logicalCenter)
        session.resumePresentation()
        #expect(session.restorationPhase == .awaitingLayout)

        // O canvas recriado já nasce no ponto gravado (o `scrollRequest` é aplicado na criação): nenhuma geometria virá depois dele.
        let target = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: saved.x, y: saved.y), zoom: session.zoom.zoom, origin: CanvasZoom.origin, in: metrics(offset: .zero))
        drive(session, metrics(offset: target))
        #expect(session.restorationPhase == .ready)
        #expect(session.restoreTarget == target)
        await session.handleWindowWillClose()
    }

    @Test("Aba que volta com o canvas parado a 2 pt do alvo (o centro gravado é arredondado) fica pronta sem o watchdog")
    func resumeWithCanvasNearTargetIsReadyWithoutWatchdog() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Quase"), registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .seconds(60)
        await makeReady(session)
        drive(session, metrics(offset: CGPoint(x: CanvasZoom.origin.x + 800, y: CanvasZoom.origin.y + 600)))
        session.suspendPresentation()
        let saved = try #require(session.workspace.canvas.logicalCenter)
        session.resumePresentation()

        // A sequência medida no app (04/11): o canvas recriado relata primeiro o começo da rolagem e depois para na última posição
        // pedida, 2 pt longe do alvo novo; nenhuma geometria vem depois disso.
        let target = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: saved.x, y: saved.y), zoom: session.zoom.zoom, origin: CanvasZoom.origin, in: metrics(offset: .zero))
        drive(session, metrics(offset: .zero))
        #expect(session.restorationPhase == .applyingPosition)
        drive(session, metrics(offset: CGPoint(x: target.x - 2, y: target.y)))
        #expect(session.restorationPhase == .ready)
        await session.handleWindowWillClose()
    }

    @Test("Aba que volta com os recuos só na 2ª geometria, e o canvas já no alvo novo, fica pronta na hora, sem o relógio")
    func resumeWithSecondGeometryAlreadyAtTheNewTargetIsReady() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Recuos"), registry: BoardSessionRegistry(library: library))
        // Longo de propósito: se o canvas ficar pronto, foi pela geometria, e não pelo relógio.
        session.restorationTimeout = .seconds(60)
        await makeReady(session)
        drive(session, metrics(offset: CGPoint(x: CanvasZoom.origin.x + 800, y: CanvasZoom.origin.y + 600)))
        session.suspendPresentation()
        let saved = try #require(session.workspace.canvas.logicalCenter)
        session.resumePresentation()

        // A 1ª geometria vem sem recuos; a 2ª traz a barra e a lista, com o canvas recriado já no alvo novo: pedir a rolagem
        // não mexeria nele, e nenhuma geometria nova viria.
        drive(session, metrics(offset: .zero))
        #expect(session.restorationPhase == .applyingPosition)
        let insets = EdgeInsets(top: 52, leading: 240, bottom: 0, trailing: 0)
        let withInsets = CanvasScrollMetrics(contentOffset: .zero, containerSize: viewport, contentSize: contentSize, contentInsets: insets)
        let target = CanvasWorkspaceMath.targetOffset(
            centering: CGPoint(x: saved.x, y: saved.y), zoom: session.zoom.zoom, origin: CanvasZoom.origin, in: withInsets)
        drive(session, withInsets.scrolled(to: target))

        #expect(session.restoreTarget == target)
        #expect(session.restorationPhase == .ready)
        await session.handleWindowWillClose()
    }

    @Test("Mural novo cuja primeira geometria já está na origem, que é o alvo, fica pronto na hora")
    func newBoardAtOriginIsReadyOnFirstGeometry() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Origem"), registry: BoardSessionRegistry(library: library))
        session.restorationTimeout = .seconds(60)
        await session.load()
        #expect(session.restorationPhase == .awaitingLayout)

        drive(session, metrics(offset: CanvasZoom.origin))
        #expect(session.restoreTarget == CanvasZoom.origin)
        #expect(session.restorationPhase == .ready)
        await session.handleWindowWillClose()
    }

    @Test("Pausar uma aba que ainda carrega não faz nada; ela restaura normalmente ao aparecer")
    func suspendBeforeLoadIsHarmless() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Carregando"), registry: BoardSessionRegistry(library: library))
        session.suspendPresentation()
        session.resumePresentation()
        #expect(session.presentationGeneration == 0, "sem mural carregado, nada muda")

        await makeReady(session)
        #expect(session.restorationPhase == .ready)
        await session.handleWindowWillClose()
    }

    @Test("Edição que chega durante a gravação de saída é gravada antes de a janela fechar")
    func editDuringLeaveFlushIsSavedBeforeClose() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Saída")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await makeReady(session)
        _ = session.model?.importText("antes da saída")
        session.captureBoardIfNeeded()
        // A gravação de saída avisa `onPersisted` enquanto ainda espera a fila: a edição chega exatamente nessa espera.
        var edited = false
        session.onPersisted = { [weak session] _, _ in
            guard !edited, let session else { return }
            edited = true
            _ = session.model?.importText("durante a saída")
            session.captureBoardIfNeeded()
        }

        await session.handleWindowWillClose()

        #expect(edited)
        let titles = try #require(try await library.open(route)).board.items.map(\.title)
        #expect(titles.contains { $0.contains("durante a saída") })
    }

    @Test("Uma segunda gravação de saída não responde \"tudo gravado\" com uma edição que chegou durante a primeira")
    func secondLeaveFlushWaitsForEditDuringTheFirst() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Duas saídas")
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library))
        await makeReady(session)
        _ = session.model?.importText("antes da saída")
        session.captureBoardIfNeeded()
        var edited = false
        session.onPersisted = { [weak session] _, _ in
            guard !edited, let session else { return }
            edited = true
            _ = session.model?.importText("durante a primeira")
            session.captureBoardIfNeeded()
        }

        let first = Task { await session.flushAndPrepareToLeave() }
        let second = Task { await session.flushAndPrepareToLeaveSuccessfully() }
        let saved = await second.value
        let titles = try #require(try await library.open(route)).board.items.map(\.title)
        await first.value

        #expect(edited)
        #expect(saved)
        #expect(titles.contains { $0.contains("durante a primeira") }, "\"tudo gravado\" só depois de a edição chegar ao disco")
        await session.handleWindowWillClose()
    }
}
