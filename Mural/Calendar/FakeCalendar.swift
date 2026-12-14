#if DEBUG || MURAL_TEST_SUPPORT
import Foundation
import MuralKit
import Observation

/// Calendário em memória, para testes e para os testes de interface: três eventos fixos (amanhã, depois de amanhã e um dia inteiro).
@MainActor
@Observable
final class FakeCalendar: CalendarProviding {
    static let work = CalendarSummary(id: "cal-work", title: "Trabalho", colorHex: "#007AFF", sourceTitle: "iCloud")
    static let personal = CalendarSummary(id: "cal-personal", title: "Pessoal", colorHex: "#34C759", sourceTitle: "iCloud")
    static let holidays = CalendarSummary(id: "cal-holidays", title: "Feriados", colorHex: "#FF9500", sourceTitle: "Brasil")

    var access: RemindersAccess
    private(set) var changeCount = 0
    /// Quando `true`, `access` passa a `granted` ao pedir.
    var grantsOnRequest = true
    private(set) var requestAccessCalls = 0
    private(set) var lookupCalls = 0
    /// Quantas vezes a folha pediu para abrir o app Calendário (nos testes de interface não abre app de verdade).
    private(set) var openNativeAppCalls = 0
    private(set) var events: [CalendarEvent]
    private var missing: Set<String> = []

    init(access: RemindersAccess = .granted, now: Date = .now) {
        self.access = access
        let calendar = Calendar.current
        func day(_ offset: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            let base = calendar.startOfDay(for: now)
            let shifted = calendar.date(byAdding: .day, value: offset, to: base) ?? base
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: shifted) ?? shifted
        }
        func make(
            _ id: String, _ title: String, _ start: Date, _ end: Date, allDay: Bool = false, place: String? = nil,
            calendar: CalendarSummary = FakeCalendar.work
        ) -> CalendarEvent {
            CalendarEvent(
                title: title,
                info: EventInfo(
                    identifier: id, externalIdentifier: "ext-\(id)", start: start, end: end, isAllDay: allDay, location: place,
                    calendarTitle: calendar.title, calendarColorHex: calendar.colorHex),
                calendarID: calendar.id)
        }
        events = [
            make("ev-1", "Reunião de planejamento", day(1, 14), day(1, 15, 30), place: "Sala 3"),
            make("ev-2", "Almoço com a equipe", day(2, 12), day(2, 13), calendar: FakeCalendar.personal),
            make("ev-3", "Feriado", day(3, 0), day(3, 23, 59), allDay: true, calendar: FakeCalendar.holidays),
        ]
    }

    // MARK: Ajustes de teste

    /// Simula um evento apagado no Calendário.
    func markMissing(identifier: String) {
        missing.insert(identifier)
        changeCount += 1
    }

    /// Simula uma mudança feita no app Calendário.
    func simulateChange() { changeCount += 1 }

    /// Acrescenta um evento (por exemplo, outra ocorrência de um evento repetido, com o mesmo identificador).
    func add(_ event: CalendarEvent) {
        events.append(event)
        changeCount += 1
    }

    /// Troca o estado de um evento (por exemplo, nova hora) e, se vier, o título, e simula a mudança.
    func replace(_ info: EventInfo, title: String? = nil) {
        if let index = events.firstIndex(where: { $0.info.identifier == info.identifier }) {
            events[index].info = info
            if let title { events[index].title = title }
        }
        changeCount += 1
    }

    // MARK: CalendarProviding

    func requestAccess() async -> RemindersAccess {
        requestAccessCalls += 1
        if access == .notDetermined { access = grantsOnRequest ? .granted : .denied }
        return access
    }

    func upcomingEvents(days: Int, calendarID: String? = nil) -> [CalendarEvent] {
        guard access == .granted else { return [] }
        // Como o real: filtra, ordena e SÓ ENTÃO corta.
        return events.filter { !missing.contains($0.info.identifier) && (calendarID == nil || $0.calendarID == calendarID) }
            .sorted { $0.info.start < $1.info.start }
            .prefix(CalendarEventLimits.maximum).map { $0 }
    }

    func calendars() -> [CalendarSummary] {
        access == .granted ? [Self.work, Self.personal, Self.holidays] : []
    }

    func lookup(_ info: EventInfo) -> EventLookup {
        lookupCalls += 1
        guard access == .granted else { return .unavailable }
        if missing.contains(info.identifier) { return .missing }
        // Como o real: pelo identificador local e, se ele se perdeu, pelo externo; repetido: a ocorrência mais perto do guardado.
        let candidates = events.filter {
            $0.info.identifier == info.identifier
                || (info.externalIdentifier != nil && $0.info.externalIdentifier == info.externalIdentifier)
        }
        return CalendarEventMatching.closest(to: info, in: candidates).map { .found($0.info, title: $0.title) } ?? .missing
    }

    func openNativeApp() { openNativeAppCalls += 1 }
}
#endif
