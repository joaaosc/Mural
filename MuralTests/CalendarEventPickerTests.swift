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
}
