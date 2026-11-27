import CoreGraphics
import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Eventos do Calendário na sessão")
@MainActor
struct BoardWindowSessionCalendarTests {
    private func root() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralCalendar-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeSession(directory: URL) async throws -> (BoardWindowSession, FakeCalendar) {
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Calendário")
        let registry = BoardSessionRegistry(library: library)
        let session = BoardWindowSession(route: route, registry: registry)
        let fake = FakeCalendar()
        session.calendar = fake
        await session.load()
        let metrics = CanvasScrollMetrics(
            contentOffset: CanvasZoom.origin, containerSize: CGSize(width: 900, height: 700),
            contentSize: CGSize(width: 12_000, height: 12_000))
        session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: metrics)
        let reached = CanvasScrollMetrics(
            contentOffset: session.zoom.scrollRequest?.point ?? .zero, containerSize: metrics.containerSize,
            contentSize: metrics.contentSize, contentInsets: metrics.contentInsets)
        for _ in 0..<3 where session.restorationPhase != .ready {
            session.restoreCanvas(boardID: session.boardID, generation: session.presentationGeneration, metrics: reached)
        }
        #expect(session.restorationPhase == .ready)
        return (session, fake)
    }

    @Test("Adicionar cria um cartão por evento, com título e estado")
    func add() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        let item = try #require(model.item(id: id))
        #expect(item.kind == .appLink)
        #expect(item.title == first.title)
        #expect(item.appLink?.app == .calendar)
        #expect(item.appLink?.event == first.info)
    }

    @Test("voltar ao app relê os eventos na hora, mesmo sem aviso novo")
    func appReturnRereadsAlways() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let first = try #require(fake.events.first)
        _ = try #require(session.addCalendarEvents([first], into: nil).first)
        await session.refreshCalendarEventsOnAppActivation()
        await session.refreshCalendarEventsOnAppActivation()
        #expect(fake.lookupCalls == 2)
    }

    @Test("trocar de aba relê os eventos só depois de um aviso do app")
    func tabReturnRereadsEventsOnlyAfterAChange() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let first = try #require(fake.events.first)
        _ = try #require(session.addCalendarEvents([first], into: nil).first)
        await session.refreshCalendarEventsOnReturn()
        await session.refreshCalendarEventsOnReturn()
        #expect(fake.lookupCalls == 1)
        fake.simulateChange()
        await session.refreshCalendarEventsOnReturn()
        #expect(fake.lookupCalls == 2)
    }

    @Test("passagem interrompida pela troca de aba: ao voltar à aba, relê")
    func interruptedPassIsRereadOnTabReturn() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let template = try #require(fake.events.first)
        let events = (0..<25).map { index -> CalendarEvent in
            var event = template
            event.info.identifier = "i-\(index)"
            event.info.externalIdentifier = "ext-i-\(index)"
            return event
        }
        for event in events { fake.add(event) }
        _ = session.addCalendarEvents(events, into: nil)
        let start = fake.lookupCalls
        // A troca de aba chega no meio da passagem: na 10ª consulta.
        let interrupting = InterruptingCalendar(base: fake) { count in
            if count == start + 10 { session.invalidatePresentation() }
        }
        session.calendar = interrupting
        await session.refreshCalendarEvents()
        session.calendar = fake
        let before = fake.lookupCalls
        #expect(before - start < 25, "a passagem parou no meio: \(before - start)")

        await session.refreshCalendarEventsOnReturn()
        #expect(fake.lookupCalls > before, "sem aviso novo, mas a passagem anterior não terminou")
    }

    @Test("três gatilhos juntos com muitos cartões fazem no máximo duas passagens, e cedem a linha principal entre lotes")
    func triggersCoalesce() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let template = try #require(fake.events.first)
        let events = (0..<25).map { index -> CalendarEvent in
            var event = template
            event.info.identifier = "m-\(index)"
            event.info.externalIdentifier = "ext-m-\(index)"
            return event
        }
        for event in events { fake.add(event) }
        _ = session.addCalendarEvents(events, into: nil)
        let before = fake.lookupCalls
        let triggers = (0..<3).map { _ in Task { await session.refreshCalendarEvents() } }
        for trigger in triggers { await trigger.value }
        let used = fake.lookupCalls - before
        #expect(used >= 25)
        #expect(used <= 50, "consultas: \(used)")
    }

    @Test("Evento que sumiu fica marcado como apagado")
    func missing() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.markMissing(identifier: first.info.identifier)
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.appLink?.event?.isMissing == true)
    }

    @Test("Mudou de hora no Calendário: o cartão grava a nova")
    func changed() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        var moved = first.info
        moved.start = moved.start.addingTimeInterval(3_600)
        moved.end = moved.end.addingTimeInterval(3_600)
        fake.replace(moved)
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.appLink?.event == moved)
        #expect(model.item(id: id)?.title == first.title)
    }

    @Test("Sem acesso, o cartão fica como está")
    func unavailable() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.markMissing(identifier: first.info.identifier)
        fake.access = .denied
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.appLink?.event == first.info)
    }

    // MARK: Título do evento

    @Test("Mudou o título no Calendário: o cartão acompanha")
    func titleChanged() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.replace(first.info, title: "Reunião de planejamento (sala 5)")
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.title == "Reunião de planejamento (sala 5)")
        #expect(model.item(id: id)?.appLink?.title == "Reunião de planejamento (sala 5)")
        #expect(model.item(id: id)?.appLink?.event == first.info, "só o título mudou")
    }

    @Test("Cartão renomeado no Mural mantém o nome; o título do Calendário fica só no registro do evento")
    func titleChangedOnRenamedCard() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        try #require(model.renameItem(id, to: "Minha reunião"))
        fake.replace(first.info, title: "Reunião de planejamento (sala 5)")
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.title == "Minha reunião")
        #expect(model.item(id: id)?.appLink?.title == "Reunião de planejamento (sala 5)")
    }

    @Test(
        "Conferir o Calendário duas vezes seguidas: a segunda não grava de novo, nem com título comprido ou com espaços nas pontas",
        arguments: ["Reunião de planejamento (sala 5)", String(repeating: "y", count: 1_500), "  Reunião com espaços \n"])
    func secondRefreshWritesNothing(calendarTitle: String) async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.replace(first.info, title: calendarTitle)
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.title != first.title, "a primeira conferência trouxe o título novo")

        let revision = model.boardRevision
        let written = model.item(id: id)
        await session.refreshCalendarEvents()
        #expect(model.boardRevision == revision, "nada mudou no Calendário: o mural não é gravado de novo")
        #expect(model.item(id: id) == written)
    }

    @Test("Evento apagado no Calendário: o título não muda")
    func titleKeptWhenMissing() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.replace(first.info, title: "Outro título")
        fake.markMissing(identifier: first.info.identifier)
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.appLink?.event?.isMissing == true)
        #expect(model.item(id: id)?.title == first.title)
        #expect(model.item(id: id)?.appLink?.title == first.title)
    }

    @Test("Sem acesso ao Calendário: o título não muda")
    func titleKeptWhenUnavailable() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let first = try #require(fake.events.first)
        let id = try #require(session.addCalendarEvents([first], into: nil).first)
        fake.replace(first.info, title: "Outro título")
        fake.access = .denied
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.title == first.title)
        #expect(model.item(id: id)?.appLink?.title == first.title)
    }

    @Test("Evento repetido: o cartão recebe o título da ocorrência dele, não o da primeira")
    func titleOfTheRightOccurrence() async throws {
        let directory = try root()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, fake) = try await makeSession(directory: directory)
        let model = try #require(session.model)
        let base = try #require(fake.events.first).info
        func occurrence(_ days: Int, title: String) -> CalendarEvent {
            var info = base
            info.identifier = "rep"
            info.externalIdentifier = "ext-rep"
            info.start = base.start.addingTimeInterval(Double(days) * 86_400)
            info.end = info.start.addingTimeInterval(5_400)
            return CalendarEvent(title: title, info: info, calendarID: FakeCalendar.work.id)
        }
        fake.add(occurrence(0, title: "Semanal"))
        fake.add(occurrence(7, title: "Semanal (com convidado)"))
        // O cartão nasce da segunda ocorrência, ainda com o título de antes de ela ser editada.
        let id = try #require(session.addCalendarEvents([occurrence(7, title: "Semanal (antigo)")], into: nil).first)
        await session.refreshCalendarEvents()
        #expect(model.item(id: id)?.title == "Semanal (com convidado)")
        #expect(model.item(id: id)?.appLink?.title == "Semanal (com convidado)")
    }
}

/// Calendário falso que avisa a cada consulta, para um teste interromper a passagem no meio.
@MainActor
final class InterruptingCalendar: CalendarProviding {
    let base: FakeCalendar
    let onLookup: (Int) -> Void
    init(base: FakeCalendar, onLookup: @escaping (Int) -> Void) {
        self.base = base
        self.onLookup = onLookup
    }

    var access: RemindersAccess { base.access }
    var changeCount: Int { base.changeCount }
    func requestAccess() async -> RemindersAccess { await base.requestAccess() }
    func upcomingEvents(days: Int, calendarID: String?) -> [CalendarEvent] {
        base.upcomingEvents(days: days, calendarID: calendarID)
    }
    func calendars() -> [CalendarSummary] { base.calendars() }
    func lookup(_ info: EventInfo) -> EventLookup {
        let result = base.lookup(info)
        onLookup(base.lookupCalls)
        return result
    }
    func openNativeApp() { base.openNativeApp() }
}
