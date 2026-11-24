import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Escolha de eventos do Calendário")
@MainActor
struct CalendarEventPickerTests {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func event(_ id: String, _ title: String, hour: Int, day: Int, allDay: Bool = false) -> CalendarEvent {
        let start = utc.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
        return CalendarEvent(
            title: title, info: EventInfo(identifier: id, start: start, end: start.addingTimeInterval(5_400), isAllDay: allDay))
    }

    @Test("A marcação perde o evento que sumiu; com calendário filtrado, só os marcados dele entram na conta")
    func pruningChosen() {
        var a = event("a", "A", hour: 9, day: 5)
        a.calendarID = "trabalho"
        var b = event("b", "B", hour: 10, day: 5)
        b.calendarID = "casa"
        var c = event("c", "C", hour: 11, day: 5)
        c.calendarID = "trabalho"
        let chosen = [a, b, c]
        #expect(CalendarEventPickerSheet.pruned(chosen, keeping: [c], calendarID: nil).map(\.title) == ["C"])
        #expect(CalendarEventPickerSheet.pruned(chosen, keeping: [c], calendarID: "trabalho").map(\.title) == ["B", "C"])
    }

    @Test("A lista agrupa por dia, na ordem recebida")
    func grouping() {
        let all = [event("1", "A", hour: 9, day: 6), event("2", "B", hour: 14, day: 6), event("3", "C", hour: 10, day: 7)]
        let days = CalendarEventGrouping.days(all, query: "", calendar: utc)
        #expect(days.map { $0.events.map(\.title) } == [["A", "B"], ["C"]])
    }

    @Test("A busca ignora maiúsculas e acentos")
    func search() {
        let all = [event("1", "Reunião", hour: 9, day: 6), event("2", "Almoço", hour: 12, day: 6)]
        #expect(CalendarEventGrouping.days(all, query: "reuniao", calendar: utc).flatMap(\.events).map(\.title) == ["Reunião"])
    }

    @Test("O filtro por calendário usa o id, não o título")
    func calendarFilter() {
        let fake = FakeCalendar()
        let events = fake.upcomingEvents(days: 60)
        #expect(fake.calendars().map(\.id) == ["cal-work", "cal-personal", "cal-holidays"])
        #expect(CalendarEventGrouping.days(events, query: "").flatMap(\.events).count == 3)
        let personal = CalendarEventGrouping.days(events, query: "", calendarID: "cal-personal").flatMap(\.events)
        #expect(personal.map(\.title) == ["Almoço com a equipe"])
        #expect(CalendarEventGrouping.days(events, query: "reuniao", calendarID: "cal-personal").isEmpty)
        #expect(FakeCalendar(access: .denied).calendars().isEmpty)
    }

    @Test("Filtro na origem: id inexistente é vazio, nil só em Todos, seleção all vira nil")
    func sourceFilter() {
        let fake = FakeCalendar()
        #expect(fake.upcomingEvents(days: 60, calendarID: "nao-existe").isEmpty)
        #expect(fake.upcomingEvents(days: 60, calendarID: nil).count == 3)
        #expect(fake.upcomingEvents(days: 60, calendarID: "cal-holidays").map(\.title) == ["Feriado"])
        #expect(CalendarEventPickerSheet.calendarID(for: CalendarEventPickerSheet.allCalendars) == nil)
        #expect(CalendarEventPickerSheet.calendarID(for: "cal-work") == "cal-work")
    }

    @Test("O filtro vale antes do corte de 500")
    func filterBeforeCut() {
        let fake = FakeCalendar()
        let base = Date(timeIntervalSinceReferenceDate: 0)
        for index in 0..<(CalendarEventLimits.maximum + 10) {
            let start = base.addingTimeInterval(TimeInterval(index))
            fake.add(
                CalendarEvent(
                    title: "Cedo \(index)",
                    info: EventInfo(identifier: "early-\(index)", start: start, end: start.addingTimeInterval(60), isAllDay: false),
                    calendarID: FakeCalendar.work.id))
        }
        #expect(fake.upcomingEvents(days: 60, calendarID: nil).count == CalendarEventLimits.maximum)
        #expect(fake.upcomingEvents(days: 60, calendarID: "cal-personal").map(\.title) == ["Almoço com a equipe"])
    }

    @Test("Hora e dia inteiro")
    func timeText() {
        let locale = Locale(identifier: "pt_BR")
        let utcZone = TimeZone(identifier: "UTC")!
        let timed = event("1", "A", hour: 14, day: 6).info
        #expect(CalendarEventFormat.timeText(timed, locale: locale, timeZone: utcZone) == "14:00 – 15:30")
        let allDay = event("2", "B", hour: 0, day: 6, allDay: true).info
        #expect(CalendarEventFormat.timeText(allDay, locale: locale, timeZone: utcZone) == "Dia inteiro")
    }

    @Test("Permissão negada não lista eventos; pedir libera")
    func access() async {
        let denied = FakeCalendar(access: .denied)
        #expect(denied.upcomingEvents(days: 60).isEmpty)
        let fresh = FakeCalendar(access: .notDetermined)
        #expect(fresh.upcomingEvents(days: 60).isEmpty)
        #expect(await fresh.requestAccess() == .granted)
        #expect(fresh.upcomingEvents(days: 60).count == 3)
    }

    @Test("Evento repetido: o lookup acha a ocorrência mais perto, com o título dela, pelo id local ou pelo externo")
    func recurringLookup() {
        let fake = FakeCalendar()
        let base = event("rep", "Semanal", hour: 9, day: 6).info
        func occurrence(_ days: Int, id: String = "rep") -> CalendarEvent {
            var info = base
            info.identifier = id
            info.externalIdentifier = "ext-rep"
            info.start = base.start.addingTimeInterval(Double(days) * 86_400)
            info.end = info.start.addingTimeInterval(5_400)
            return CalendarEvent(title: "Semanal \(days)", info: info)
        }
        fake.add(occurrence(0))
        fake.add(occurrence(7))
        var saved = occurrence(7).info
        #expect(fake.lookup(saved) == .found(occurrence(7).info, title: "Semanal 7"))
        saved.identifier = "id-perdido"
        #expect(fake.lookup(saved) == .found(occurrence(7).info, title: "Semanal 7"), "pelo externo")
        saved.start = saved.start.addingTimeInterval(3 * 86_400)
        #expect(fake.lookup(saved) == .missing, "a ocorrência saiu do lugar")
    }

    @Test("Eventos repetidos marcados em dois dias viram dois cartões, e o mesmo dia não duplica")
    func recurringCards() throws {
        let base = event("rep", "Semanal", hour: 9, day: 6).info
        func card(_ days: Int) -> AppLinkDraft {
            var info = base
            info.externalIdentifier = "ext-rep"
            info.start = base.start.addingTimeInterval(Double(days) * 86_400)
            info.end = info.start.addingTimeInterval(5_400)
            return AppLinkDraft(app: .calendar, url: info.calendarURL!, title: "Semanal", event: info)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("MuralRecurring-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = BoardModel(board: Board(items: []), store: BoardStore(directory: directory), persistence: .deferred)
        #expect(model.importAppLinks([card(0), card(7), card(0)]).count == 2)
    }

    @Test("calendarURL: dia, escape da barra e identificador vazio")
    func calendarURL() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 6, hour: 12)))
        let plain = EventInfo(identifier: "AB-12", start: noon, end: noon)
        #expect(plain.calendarURL?.absoluteString == "ical://ekevent/20261106/AB-12?method=show&options=more")
        let tricky = EventInfo(identifier: "a/b c", start: noon, end: noon)
        #expect(tricky.calendarURL?.absoluteString == "ical://ekevent/20261106/a%2Fb%20c?method=show&options=more")
        #expect(EventInfo(identifier: "", start: noon, end: noon).calendarURL == nil)
        // Dia inteiro: vale o dia no fuso guardado, não o do Mac.
        let allDayStart = try #require(utc.date(from: DateComponents(year: 2026, month: 11, day: 6)))
        #expect(
            EventInfo(identifier: "X", start: allDayStart, end: allDayStart, isAllDay: true).calendarURL?.path.hasPrefix("/20261106/")
                == true)
    }

    @Test("Dia inteiro formata no fuso guardado, com hora no fuso do Mac")
    func zones() throws {
        let locale = Locale(identifier: "pt_BR")
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let utcZone = try #require(TimeZone(identifier: "UTC"))
        let start = try #require(utc.date(from: DateComponents(year: 2026, month: 11, day: 6)))
        let allDay = EventInfo(identifier: "1", start: start, end: start, isAllDay: true)
        #expect(CalendarEventFormat.dayText(allDay, locale: locale, timeZone: tokyo) == "6", "sem fuso guardado vale UTC")
        let timed = EventInfo(identifier: "2", start: start.addingTimeInterval(20 * 3_600), end: start.addingTimeInterval(21 * 3_600))
        #expect(CalendarEventFormat.dayText(timed, locale: locale, timeZone: tokyo) == "7", "20:00 UTC já é dia 7 em Tóquio")
        #expect(CalendarEventFormat.dayText(timed, locale: locale, timeZone: utcZone) == "6")
    }
}
