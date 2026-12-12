import AppKit
import EventKit
import Foundation
import MuralKit
import Observation

/// Ponte real com o app Calendário, pelo EventKit.
@MainActor
@Observable
final class EventKitCalendar: CalendarProviding {
    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NotificationCenter.ObservationToken?
    private(set) var changeCount = 0
    /// A permissão como o último aviso do app a deixou (ver `EventKitReminders`): só ela é acompanhada pelas faces.
    private var observedAccess: RemindersAccess

    init() {
        observedAccess = Self.currentAccess
        observer = NotificationCenter.default.addObserver(of: store, for: .changed) { [weak self] _ in
            self?.noteChange()
        }
    }

    var access: RemindersAccess {
        _ = observedAccess
        return Self.currentAccess
    }

    private static var currentAccess: RemindersAccess {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        default: .denied
        }
    }

    private func noteChange() {
        changeCount += 1
        let current = Self.currentAccess
        if current != observedAccess { observedAccess = current }
    }

    func requestAccess() async -> RemindersAccess {
        _ = try? await store.requestFullAccessToEvents()
        noteChange()
        return access
    }

    private let queries = CalendarQueries()

    func upcomingEvents(days: Int, calendarID: String?) async -> [CalendarEvent] {
        guard access == .granted else { return [] }
        return await queries.upcomingEvents(days: days, calendarID: calendarID)
    }

    func calendars() async -> [CalendarSummary] {
        guard access == .granted else { return [] }
        return await queries.calendars()
    }

    func lookup(_ info: EventInfo) async -> EventLookup {
        guard access == .granted else { return .unavailable }
        return await queries.lookup(info)
    }

    func openNativeApp() {
        if !AppleAppCatalog.openApp(bundleID: AppleApp.calendar.bundleID) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        }
    }
}

private actor CalendarQueries {
    private lazy var store = EKEventStore()

    func upcomingEvents(days: Int, calendarID: String?) -> [CalendarEvent] {
        let start = Calendar.current.startOfDay(for: .now)
        guard let end = Calendar.current.date(byAdding: .day, value: days, to: start) else { return [] }
        // Calendário que sumiu (id desconhecido): lista vazia, nunca "todos".
        var scope: [EKCalendar]?
        if let calendarID {
            guard let calendar = store.calendar(withIdentifier: calendarID) else { return [] }
            scope = [calendar]
        }
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: scope))
        return events.sorted { $0.startDate < $1.startDate }
            .prefix(CalendarEventLimits.maximum)
            .map(Self.calendarEvent(of:))
    }

    func calendars() -> [CalendarSummary] {
        return store.calendars(for: .event).map {
            CalendarSummary(
                id: $0.calendarIdentifier, title: $0.title, colorHex: EventKitReminders.hex($0.cgColor), sourceTitle: $0.source?.title)
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    func lookup(_ info: EventInfo) -> EventLookup {
        // Evento importado de pacote não tem identificador: procurar com texto vazio seria um tiro no escuro.
        guard !info.identifier.isEmpty else { return .unavailable }
        guard let event = findEvent(info) else { return .missing }
        guard event.hasRecurrenceRules else { return .found(Self.info(of: event), title: event.title ?? "") }
        // Repetido: o identificador vale para todas as ocorrências e a busca devolve a primeira. Procura a ocorrência do cartão
        // perto da data guardada (e traz o título dela, não o da primeira); se ela saiu do lugar, conta como não encontrada.
        let day: TimeInterval = 86_400
        let predicate = store.predicateForEvents(
            withStart: info.start.addingTimeInterval(-day), end: info.end.addingTimeInterval(day), calendars: nil)
        let candidates = store.events(matching: predicate)
            .filter { $0.calendarItemIdentifier == event.calendarItemIdentifier }.map(Self.calendarEvent(of:))
        return CalendarEventMatching.closest(to: info, in: candidates).map { .found($0.info, title: $0.title) } ?? .missing
    }

    // MARK: Apoio

    /// Procura pelo identificador local; se ele se perdeu numa sincronização completa, pelo externo.
    private func findEvent(_ info: EventInfo) -> EKEvent? {
        if let event = store.calendarItem(withIdentifier: info.identifier) as? EKEvent { return event }
        if let external = info.externalIdentifier {
            return store.calendarItems(withExternalIdentifier: external).lazy.compactMap { $0 as? EKEvent }.first
        }
        return nil
    }

    private static func calendarEvent(of event: EKEvent) -> CalendarEvent {
        CalendarEvent(title: event.title ?? "", info: info(of: event), calendarID: event.calendar?.calendarIdentifier)
    }

    private static func info(of event: EKEvent) -> EventInfo {
        EventInfo(
            identifier: event.calendarItemIdentifier,
            externalIdentifier: event.calendarItemExternalIdentifier,
            start: event.startDate,
            end: max(event.endDate, event.startDate),
            isAllDay: event.isAllDay,
            location: event.location.flatMap { $0.isEmpty ? nil : $0 },
            calendarTitle: event.calendar?.title,
            calendarColorHex: EventKitReminders.hex(event.calendar?.cgColor),
            timeZone: event.timeZone?.identifier)
    }
}
