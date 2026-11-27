import EventKit
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Lembretes na sessão")
@MainActor
struct RemindersSessionTests {
    // MARK: Apoio

    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralReminders-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeReady(_ session: BoardWindowSession) async throws {
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin,
            containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        // O alvo é o último pedido de rolagem da sessão (sem pedido, a origem).
        let target = session.zoom.scrollRequest?.point ?? .zero
        let reached = CanvasScrollMetrics(
            contentOffset: target,
            containerSize: metrics.containerSize,
            contentSize: metrics.contentSize,
            contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
    }

    private func makeSession(
        directory: URL, access: RemindersAccess = .granted
    ) async throws -> (BoardWindowSession, FakeReminders) {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Lembretes")
        let registry = BoardSessionRegistry(library: library)
        let session = BoardWindowSession(route: route, registry: registry)
        let fake = FakeReminders(access: access)
        session.reminders = fake
        try await makeReady(session)
        return (session, fake)
    }

    private func firstSnapshot(_ fake: FakeReminders) async -> ReminderSnapshot {
        try! await fake.reminders(inList: "casa", includingCompleted: false).first!
    }

    // MARK: Sessão

    @Test("addReminders cria cartões na pasta aberta")
    func addInFolder() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let folder = model.createFolder(named: "Pasta")
        session.setNavigation(path: [.collection(folder.id)], filter: nil)
        let snapshot = await firstSnapshot(fake)
        let ids = session.addReminders([snapshot])
        let id = try #require(ids.first)
        let item = try #require(model.item(id: id))
        #expect(item.kind == .reminder)
        #expect(item.parentID == folder.id)
    }

    @Test("addReminders(into:) usa a pasta guardada ao abrir a folha, mesmo com a navegação em outra")
    func addIntoRequestedFolder() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let requested = model.createFolder(named: "Pedida")
        let other = model.createFolder(named: "Aberta depois")
        session.setNavigation(path: [.collection(other.id)], filter: nil)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot], into: requested.id).first)
        #expect(model.item(id: id)?.parentID == requested.id)
        // Sem pasta pedida, o cartão vai para a raiz do mural, e não para a pasta aberta agora.
        let second = try #require(session.addReminders([snapshot], into: nil).first)
        #expect(model.item(id: second)?.parentID == nil)
    }

    @Test("addReminders(into:) com pasta apagada enquanto a folha estava aberta põe os cartões na raiz")
    func addIntoDeletedFolderGoesToRoot() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let requested = model.createFolder(named: "Apagada")
        model.delete(requested.id)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot], into: requested.id).first)
        #expect(model.item(id: id)?.parentID == nil)
    }

    @Test("refresh atualiza título e estado mudados no Lembretes")
    func refreshUpdates() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        var snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        snapshot.title = "Comprar pão integral"
        snapshot.isCompleted = true
        fake.replace(snapshot)
        await session.refreshReminders()
        let item = try #require(model.item(id: id))
        #expect(item.title == "Comprar pão integral")
        #expect(item.reminder?.isCompleted == true)
    }

    @Test("refresh marca como apagado o lembrete que sumiu")
    func refreshMissing() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        fake.remove(identifier: snapshot.identifier)
        await session.refreshReminders()
        #expect(model.item(id: id)?.reminder?.isMissing == true)
    }

    @Test("voltar ao app relê os lembretes na hora, mesmo sem aviso novo")
    func appReturnRereadsAlways() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let snapshot = await firstSnapshot(fake)
        _ = try #require(session.addReminders([snapshot]).first)
        await session.refreshRemindersOnAppActivation()
        await session.refreshRemindersOnAppActivation()
        #expect(fake.lookupCalls == 2)
    }

    @Test("trocar de aba relê os lembretes só depois de um aviso do app")
    func tabReturnRereadsOnlyAfterAChange() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let snapshot = await firstSnapshot(fake)
        _ = try #require(session.addReminders([snapshot]).first)
        await session.refreshRemindersOnReturn()
        await session.refreshRemindersOnReturn()
        #expect(fake.lookupCalls == 1)
        fake.simulateChange()
        await session.refreshRemindersOnReturn()
        #expect(fake.lookupCalls == 2)
    }

    @Test("passagem interrompida pela troca de aba: ao voltar à aba, relê")
    func interruptedPassIsRereadOnTabReturn() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let snapshots = (0..<25).map { ReminderSnapshot(identifier: "i-\($0)", title: "Lembrete \($0)", listTitle: "Casa") }
        for snapshot in snapshots { fake.add(snapshot) }
        _ = session.addReminders(snapshots)
        fake.lookupDelay = .milliseconds(5)
        let pass = Task { await session.refreshReminders() }
        await waitUntil("a passagem começou") { fake.lookupCalls >= 2 }
        session.invalidatePresentation()
        await pass.value
        let before = fake.lookupCalls
        #expect(before < 25, "a passagem parou no meio: \(before)")

        fake.lookupDelay = nil
        await session.refreshRemindersOnReturn()
        #expect(fake.lookupCalls > before, "sem aviso novo, mas a passagem anterior não terminou")
    }

    @Test("três gatilhos juntos fazem no máximo duas passagens (uma em voo e uma pendente), não três")
    func triggersCoalesce() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let snapshots = (0..<25).map { ReminderSnapshot(identifier: "m-\($0)", title: "Lembrete \($0)", listTitle: "Casa") }
        for snapshot in snapshots { fake.add(snapshot) }
        _ = session.addReminders(snapshots)
        fake.lookupDelay = .milliseconds(2)
        let triggers = (0..<3).map { _ in Task { await session.refreshReminders() } }
        for trigger in triggers { await trigger.value }
        #expect(fake.lookupCalls >= 25)
        #expect(fake.lookupCalls <= 50, "consultas: \(fake.lookupCalls)")
    }

    @Test("resultado lido antes de a pessoa concluir o cartão não desfaz a conclusão")
    func staleResultDoesNotOverwrite() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        fake.lookupDelay = .milliseconds(150)
        let pass = Task { await session.refreshReminders() }
        await Task.yield()
        var done = snapshot
        done.isCompleted = true
        model.updateReminder(id, with: done)
        await pass.value
        #expect(model.item(id: id)?.reminder?.isCompleted == true)
    }

    @Test("concluir com erro devolve o cartão ao estado do app Lembretes")
    func toggleFailureResyncs() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        var snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        // Concluído no app, sem o cartão saber; depois a gravação do cartão falha.
        snapshot.isCompleted = true
        fake.replace(snapshot)
        fake.failsToComplete = true
        await session.toggleReminder(id)
        #expect(model.lastError != nil)
        #expect(model.item(id: id)?.reminder?.isCompleted == true, "o cartão mostra o que o app Lembretes tem")
    }

    @Test("sem acesso ao app, o aviso do cartão nomeia o app; com acesso, não há aviso")
    func accessNotice() {
        #expect(SystemAccessNotice.text(app: "Lembretes", access: .denied) == "Sem acesso ao Lembretes")
        #expect(SystemAccessNotice.text(app: "Calendário", access: .restricted) == "Sem acesso ao Calendário")
        #expect(SystemAccessNotice.text(app: "Lembretes", access: .notDetermined) == nil)
        #expect(SystemAccessNotice.text(app: "Lembretes", access: .granted) == nil)
    }

    @Test("o aviso sai do provedor injetado, nos três estados de permissão")
    func accessNoticeFollowsInjectedProvider() {
        let reminders = FakeReminders(access: .notDetermined)
        let calendar = FakeCalendar(access: .notDetermined)
        #expect(SystemAccessNotice.reminders(reminders) == nil)
        #expect(SystemAccessNotice.calendar(calendar) == nil)
        reminders.access = .denied
        calendar.access = .restricted
        #expect(SystemAccessNotice.reminders(reminders) == "Sem acesso ao Lembretes")
        #expect(SystemAccessNotice.calendar(calendar) == "Sem acesso ao Calendário")
        reminders.access = .granted
        calendar.access = .granted
        #expect(SystemAccessNotice.reminders(reminders) == nil)
        #expect(SystemAccessNotice.calendar(calendar) == nil)
    }

    @Test("refresh sem acesso não muda nada")
    func refreshWithoutAccess() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        fake.remove(identifier: snapshot.identifier)
        fake.access = .denied
        await session.refreshReminders()
        #expect(model.item(id: id)?.reminder == snapshot)
    }

    @Test("toggle marca no Lembretes e no cartão")
    func toggleCompletes() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        await session.toggleReminder(id)
        #expect(fake.setCompletedCalls.map(\.completed) == [true])
        #expect(fake.all.first { $0.identifier == snapshot.identifier }?.isCompleted == true)
        #expect(model.item(id: id)?.reminder?.isCompleted == true)
        await session.toggleReminder(id)
        #expect(model.item(id: id)?.reminder?.isCompleted == false)
    }

    @Test("erro ao marcar mostra o aviso e preserva o cartão")
    func toggleFailure() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        fake.failsToComplete = true
        await session.toggleReminder(id)
        #expect(model.lastError == "Não foi possível marcar o lembrete no app Lembretes.")
        #expect(model.item(id: id)?.reminder?.isCompleted == false)
    }

    @Test("openReminder repassa o lembrete à ponte")
    func open() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let snapshot = await firstSnapshot(fake)
        let id = try #require(session.addReminders([snapshot]).first)
        session.openReminder(id)
        #expect(fake.openedIdentifiers == [snapshot.identifier])
    }

    @Test("lembrete importado fica como está: sem busca, sem marcar, sem abrir e sem virar apagado")
    func detachedReminderIsLeftAlone() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        var detached = await firstSnapshot(fake)
        detached.identifier = ""
        detached.externalIdentifier = nil
        let id = try #require(session.addReminders([detached]).first)
        #expect(detached.isDetached)
        await session.refreshReminders()
        await session.toggleReminder(id)
        session.openReminder(id)
        #expect(fake.lookupCalls == 0)
        #expect(fake.setCompletedCalls.isEmpty)
        #expect(fake.openedIdentifiers.isEmpty)
        #expect(model.item(id: id)?.reminder == detached)
    }

    // MARK: Central e conversão

    @Test("RemindersCenter usa a versão falsa nos testes de interface")
    func center() {
        // Os testes hospedados não passam `-uiTesting`; só confere que a central existe sem acesso real.
        #expect(RemindersCenter.shared is FakeReminders == LaunchConfiguration.isUITesting)
    }

    @Test("EKReminder vira snapshot, com hora e sem hora")
    func conversion() {
        let reminder = EKReminder(eventStore: EKEventStore())
        reminder.title = "Ligar"
        reminder.notes = "Notas"
        reminder.priority = 5
        reminder.dueDateComponents = DateComponents(
            calendar: Calendar(identifier: .gregorian), year: 2030, month: 5, day: 4)
        var snapshot = EventKitReminders.snapshot(of: reminder)
        #expect(snapshot.title == "Ligar")
        #expect(snapshot.notes == "Notas")
        #expect(snapshot.priority == 5)
        #expect(snapshot.dueDate != nil)
        #expect(snapshot.dueHasTime == false)
        reminder.dueDateComponents = DateComponents(
            calendar: Calendar(identifier: .gregorian), year: 2030, month: 5, day: 4, hour: 9, minute: 30)
        snapshot = EventKitReminders.snapshot(of: reminder)
        #expect(snapshot.dueHasTime == true)
    }
}
