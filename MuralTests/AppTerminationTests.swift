import AppKit
import Foundation
import MuralKit
import Testing

@testable import Mural

/// Sair do app espera as janelas de mural gravarem (⌘Q, logout, reinício).
@Suite("Término do app")
@MainActor
struct AppTerminationTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralTermination-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeReady(_ session: BoardWindowSession) async {
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        }
    }

    @Test("Sair grava as edições pendentes de todas as janelas abertas")
    func flushAllSavesEveryOpenWindow() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let registry = BoardSessionRegistry(library: library)
        let open = OpenBoardSessions()
        let routeA = try await library.createNamedBoard("A")
        let routeB = try await library.createNamedBoard("B")
        let a = BoardWindowSession(route: routeA, registry: registry, openSessions: open)
        let b = BoardWindowSession(route: routeB, registry: registry, openSessions: open)
        await makeReady(a)
        await makeReady(b)
        #expect(open.live.count == 2)

        // Editado logo antes do ⌘Q: o debounce de 250 ms ainda não disparou.
        _ = a.model?.importText("pendente em A")
        a.captureBoardIfNeeded()
        _ = b.model?.importText("pendente em B")
        b.captureBoardIfNeeded()

        let unsaved = await open.flushAll(timeout: .seconds(30))
        #expect(unsaved.isEmpty)
        #expect(try #require(try await library.open(routeA)).board.items.contains { $0.title.contains("em A") })
        #expect(try #require(try await library.open(routeB)).board.items.contains { $0.title.contains("em B") })
    }

    @Test("Uma aba com gravação pendente não deixa outra aba perder a legenda em edição")
    func flushIncludesFocusedCaption() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let registry = BoardSessionRegistry(library: library)
        let open = OpenBoardSessions()
        let a = BoardWindowSession(route: try await library.createNamedBoard("A"), registry: registry, openSessions: open)
        let b = BoardWindowSession(route: try await library.createNamedBoard("B"), registry: registry, openSessions: open)
        await makeReady(a)
        await makeReady(b)
        let item = try #require(b.model?.importText("Texto"))
        await b.flushAndPrepareToLeave()
        #expect(!b.hasUnsavedChanges)
        _ = a.model?.importText("Outra edição")
        a.captureBoardIfNeeded()
        b.setCaptionDraft(" Legenda ", for: item.id)
        #expect(b.hasUnsavedChanges)
        #expect(await open.flushAll(timeout: .seconds(10)).isEmpty)
        #expect(!b.hasUnsavedChanges)
        let saved = try #require(try await library.open(b.route))
        #expect(saved.board.item(id: item.id)?.caption == "Legenda")
    }

    @Test("Uma gravação que falha é relatada pelo título do mural")
    func flushAllReportsFailures() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let route = try await BoardLibrary(rootDirectory: directory).createNamedBoard("Falha")
        let failing = BoardLibrary(
            rootDirectory: directory, repositoryFaultInjection: BoardRepositoryFaultInjection(points: [.beforeSwap]))
        let open = OpenBoardSessions()
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: failing), openSessions: open)
        await makeReady(session)
        // Sem `captureBoardIfNeeded`: a gravação captura sozinha, e o autosave que ela agenda gastaria a única falha simulada.
        _ = session.model?.importText("não vai gravar")

        #expect(await open.flushAll(timeout: .seconds(5)) == ["Falha"])
    }

    @Test("Uma gravação presa não segura o término além do prazo")
    func flushAllHonoursTimeout() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let route = try await BoardLibrary(rootDirectory: directory).createNamedBoard("Presa")
        let gate = BoardRepositoryFaultGate()
        let stuck = BoardLibrary(
            rootDirectory: directory,
            repositoryFaultInjection: BoardRepositoryFaultInjection(points: [.beforeSwap], gate: gate))
        let open = OpenBoardSessions()
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: stuck), openSessions: open)
        await makeReady(session)
        _ = session.model?.importText("presa")
        session.captureBoardIfNeeded()

        // A gravação só anda depois do `release`: voltar antes dele já prova que o prazo valeu.
        #expect(await open.flushAll(timeout: .milliseconds(200)) == ["Presa"])
        await gate.release()
    }

    @Test("O delegate termina na hora sem janelas e depois de gravar com janelas")
    func delegateRepliesAfterFlushing() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Delegate")
        let open = OpenBoardSessions()
        let delegate = MuralAppDelegate()
        delegate.openSessions = open
        var replies: [Bool] = []
        delegate.reply = { replies.append($0) }
        delegate.requestTermination = { Issue.record("não deveria pedir a saída de novo") }
        delegate.confirmQuitWithUnsavedBoards = { _ in
            Issue.record("não deveria perguntar: tudo foi salvo")
            return false
        }
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateNow)

        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library), openSessions: open)
        await makeReady(session)
        _ = session.model?.importText("salvo ao sair")
        session.captureBoardIfNeeded()
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where replies.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(replies == [true])
        #expect(try #require(try await library.open(route)).board.items.contains { $0.title.contains("salvo ao sair") })
    }

    @Test("Rascunhos recusados sobrevivem ao fechamento e impedem saída silenciosa")
    func closedSessionsRetainDraftsAndWarnOnQuit() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let registry = BoardSessionRegistry(library: library)
        let open = OpenBoardSessions()
        for name in ["Primeiro", "Segundo"] {
            let route = try await library.createNamedBoard(name)
            let session = BoardWindowSession(route: route, registry: registry, openSessions: open)
            await makeReady(session)
            let model = try #require(session.model)
            let note = try #require(model.importText("Original", as: .text))
            session.setNoteDraft(NoteDraft(title: name, text: "Texto de \(name)"), for: note.id)
            model.isReadOnly = true
            await session.handleWindowWillClose()
        }
        #expect(open.live.isEmpty)
        #expect(open.retainedDrafts.count == 2)
        #expect(open.unwrittenDraftText?.contains("Texto de Primeiro") == true)
        #expect(open.unwrittenDraftText?.contains("Texto de Segundo") == true)

        let delegate = MuralAppDelegate()
        delegate.openSessions = open
        var replies: [Bool] = []
        delegate.reply = { replies.append($0) }
        var questions = 0
        var terminationRequests = 0
        delegate.requestTermination = { terminationRequests += 1 }
        delegate.confirmQuitWithDrafts = { text in
            questions += 1
            #expect(text?.contains("Texto de Primeiro") == true)
            return false
        }
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where questions == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(questions == 1)
        #expect(terminationRequests == 0)
        #expect(replies == [false])
        #expect(open.retainedDrafts.count == 2)
        open.discardRetainedDrafts(open.closedDraftSnapshot)
        #expect(open.retainedDrafts.isEmpty)
    }

    @Test("Sair de mural aberto em somente leitura identifica o rascunho recusado")
    func openReadOnlyDraftIsNotReportedAsSaved() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Compartilhado")
        let open = OpenBoardSessions()
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library), openSessions: open)
        await makeReady(session)
        let model = try #require(session.model)
        let note = try #require(model.importText("Original", as: .text))
        session.setNoteDraft(NoteDraft(text: "Edição local"), for: note.id)
        model.isReadOnly = true
        #expect(await open.flushAll(timeout: .seconds(5)) == ["Compartilhado"])
        #expect(open.unwrittenDraftText?.contains("Edição local") == true)
        await session.handleWindowWillClose()
        open.discardRetainedDrafts(open.closedDraftSnapshot)
    }
    @Test("Sair confirma novamente quando o rascunho muda durante o aviso")
    func quitRechecksDraftAfterConfirmation() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Mural")
        let open = OpenBoardSessions()
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library), openSessions: open)
        await makeReady(session)
        let model = try #require(session.model)
        let note = try #require(model.importText("Original", as: .text))
        session.setNoteDraft(NoteDraft(text: "Primeiro"), for: note.id)
        model.isReadOnly = true
        let delegate = MuralAppDelegate()
        delegate.openSessions = open
        var replies: [Bool] = []
        var warnings = 0
        delegate.reply = { replies.append($0) }
        delegate.confirmQuitWithDrafts = { _ in
            warnings += 1
            if warnings == 1 { session.setNoteDraft(NoteDraft(text: "Mudou"), for: note.id) }
            return warnings == 1
        }
        delegate.confirmQuitWithUnsavedBoards = { _ in true }
        var terminationRequests = 0
        delegate.requestTermination = { terminationRequests += 1 }
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where warnings < 2 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(warnings == 2)
        #expect(terminationRequests == 0, "a segunda resposta foi \"não sai\"")
        #expect(replies == [false])
    }

    @Test("Saída cancelada mantém o desfazer e o arquivo; a confirmada acaba o histórico e apaga o arquivo sem cartão")
    func quitEndsUndoOnlyWhenConfirmed() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Mural")
        let open = OpenBoardSessions()
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library), openSessions: open)
        await makeReady(session)
        let model = try #require(session.model)
        let undo = UndoManager()
        undo.groupsByEvent = false
        session.undoManager = undo
        let image = try #require(model.importData(Data([1, 2, 3]), fileExtension: "png", kind: .image, title: "Foto"))
        let url = try #require(model.fileURL(for: image))
        session.captureBoardIfNeeded()
        undo.beginUndoGrouping()
        session.delete(image.id)
        undo.endUndoGrouping()
        // Um rascunho que não grava faz a saída perguntar, e a pessoa responde.
        let note = try #require(model.importText("Original", as: .text))
        session.setNoteDraft(NoteDraft(text: "Rascunho"), for: note.id)
        model.isReadOnly = true

        let delegate = MuralAppDelegate()
        delegate.openSessions = open
        var replies: [Bool] = []
        delegate.reply = { replies.append($0) }
        var cancelQuestions = 0
        var terminationRequests = 0
        delegate.requestTermination = { terminationRequests += 1 }
        delegate.confirmQuitWithDrafts = { _ in
            cancelQuestions += 1
            return false
        }

        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where cancelQuestions == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(cancelQuestions == 1, "cancelar é uma resposta à pergunta")
        #expect(terminationRequests == 0)
        #expect(replies == [false])
        #expect(undo.canUndo, "a saída cancelada mantém o desfazer")
        #expect(FileManager.default.fileExists(atPath: url.path))

        // Confirmar: a saída responde "não sai", pergunta fora da espera e pede a saída de novo, que sai sem perguntar.
        var questions = 0
        delegate.confirmQuitWithDrafts = { _ in
            questions += 1
            #expect(undo.canUndo, "o desfazer só acaba depois da confirmação")
            return true
        }
        delegate.confirmQuitWithUnsavedBoards = { _ in true }
        delegate.requestTermination = {
            terminationRequests += 1
            _ = delegate.applicationShouldTerminate(NSApplication.shared)
        }
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where replies.count < 3 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(replies == [false, false, true])
        #expect(questions == 1, "uma pergunta só: o pedido seguinte à confirmação sai sem perguntar")
        #expect(terminationRequests == 1)
        #expect(!undo.canUndo)
        #expect(!FileManager.default.fileExists(atPath: url.path), "o arquivo do cartão apagado sai do pacote")
        open.discardRetainedDrafts(open.closedDraftSnapshot)
    }

    @Test("Com rascunho retido, a pergunta só abre depois de a saída ter respondido \"não sai\"")
    func quitQuestionOpensAfterTheReply() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let open = OpenBoardSessions()
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Retido"), registry: BoardSessionRegistry(library: library),
            openSessions: open)
        await makeReady(session)
        let model = try #require(session.model)
        let note = try #require(model.importText("Original", as: .text))
        session.setNoteDraft(NoteDraft(text: "Retido"), for: note.id)
        model.isReadOnly = true
        await session.handleWindowWillClose()
        #expect(open.retainedDrafts.count == 1)

        let delegate = MuralAppDelegate()
        delegate.openSessions = open
        var replies: [Bool] = []
        var repliesWhenAsked: [Bool]?
        delegate.reply = { replies.append($0) }
        delegate.confirmQuitWithDrafts = { _ in
            repliesWhenAsked = replies
            return false
        }
        delegate.requestTermination = { Issue.record("cancelar não pede a saída de novo") }
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where repliesWhenAsked == nil { try await Task.sleep(for: .milliseconds(20)) }
        #expect(repliesWhenAsked == [false], "a pergunta não pode abrir com a resposta da saída pendente")
        #expect(replies == [false])
        #expect(open.retainedDrafts.count == 1, "cancelar não perde o rascunho")
        open.discardRetainedDrafts(open.closedDraftSnapshot)
    }

    @Test("Um segundo pedido de saída entre a resposta \"não sai\" e a pergunta não abre outra pergunta")
    func secondQuitWhileQuestionIsPendingIsIgnored() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let open = OpenBoardSessions()
        let session = BoardWindowSession(
            route: try await library.createNamedBoard("Dois pedidos"), registry: BoardSessionRegistry(library: library),
            openSessions: open)
        await makeReady(session)
        let model = try #require(session.model)
        let note = try #require(model.importText("Original", as: .text))
        session.setNoteDraft(NoteDraft(text: "Retido"), for: note.id)
        model.isReadOnly = true
        await session.handleWindowWillClose()

        @MainActor final class Probe { var secondReply: NSApplication.TerminateReply? }
        let probe = Probe()
        let delegate = MuralAppDelegate()
        delegate.openSessions = open
        var replies: [Bool] = []
        var questions = 0
        delegate.requestTermination = { Issue.record("cancelar não pede a saída de novo") }
        delegate.reply = { answer in
            replies.append(answer)
            guard replies.count == 1 else { return }
            // O ⌘Q que chega na volta do laço logo depois da resposta, antes do bloco da pergunta (os blocos rodam na ordem).
            RunLoop.main.perform(inModes: [.default]) {
                MainActor.assumeIsolated { probe.secondReply = delegate.applicationShouldTerminate(NSApplication.shared) }
            }
        }
        delegate.confirmQuitWithDrafts = { _ in
            questions += 1
            return false
        }
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where questions == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(probe.secondReply == .terminateCancel)
        #expect(questions == 1)
        #expect(replies == [false])
        open.discardRetainedDrafts(open.closedDraftSnapshot)
    }

    @Test("Pedido de saída do sistema com tudo gravado sai sem perguntar")
    func systemQuitWithEverythingSavedDoesNotAsk() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Desligar")
        let open = OpenBoardSessions()
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library), openSessions: open)
        await makeReady(session)
        _ = session.model?.importText("gravado ao desligar")
        session.captureBoardIfNeeded()

        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication), targetDescriptor: nil,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        event.setAttribute(NSAppleEventDescriptor(enumCode: OSType(kAEShutDown)), forKeyword: AEKeyword(kAEQuitReason))
        let delegate = MuralAppDelegate()
        delegate.openSessions = open
        delegate.currentAppleEvent = { event }
        var replies: [Bool] = []
        delegate.reply = { replies.append($0) }
        delegate.confirmQuitWithDrafts = { _ in
            Issue.record("não deveria perguntar: tudo foi salvo")
            return false
        }
        delegate.confirmQuitWithUnsavedBoards = { _ in
            Issue.record("não deveria perguntar: tudo foi salvo")
            return false
        }
        delegate.requestTermination = { Issue.record("não deveria pedir a saída de novo") }
        #expect(delegate.applicationShouldTerminate(NSApplication.shared) == .terminateLater)
        for _ in 0..<100 where replies.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(replies == [true])
        #expect(try #require(try await library.open(route)).board.items.contains { $0.title.contains("gravado ao desligar") })
        await session.handleWindowWillClose()
    }

    @Test("Descarte não remove rascunho alterado depois da confirmação")
    func discardRechecksDraft() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Mural")
        let open = OpenBoardSessions()
        let session = BoardWindowSession(route: route, registry: BoardSessionRegistry(library: library), openSessions: open)
        await makeReady(session)
        let model = try #require(session.model)
        let note = try #require(model.importText("Original", as: .text))
        session.setNoteDraft(NoteDraft(text: "Primeiro"), for: note.id)
        model.isReadOnly = true
        await session.handleWindowWillClose()
        let snapshot = open.closedDraftSnapshot
        session.setNoteDraft(NoteDraft(text: "Mudou"), for: note.id)
        open.discardRetainedDrafts(snapshot)
        #expect(open.retainedDrafts.count == 1)
    }

}
