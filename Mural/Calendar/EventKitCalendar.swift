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

    init() {
        observer = NotificationCenter.default.addObserver(of: store, for: .changed) { [weak self] _ in
            self?.changeCount += 1
        }
    }

    var access: RemindersAccess {
        // Lê o contador para a observação reavaliar depois de uma mudança.
        _ = changeCount
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .granted
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        default: return .denied
        }
    }

    func requestAccess() async -> RemindersAccess {
        _ = try? await store.requestFullAccessToEvents()
        changeCount += 1
        return access
    }

    func upcomingEvents(days: Int) -> [CalendarEvent] {
        guard access == .granted else { return [] }
        let start = Calendar.current.startOfDay(for: .now)
        guard let end = Calendar.current.date(byAdding: .day, value: days, to: start) else { return [] }
        let events = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: nil))
        return events.sorted { $0.startDate < $1.startDate }
            .prefix(CalendarEventLimits.maximum)
            .map { CalendarEvent(title: $0.title ?? "", info: Self.info(of: $0)) }
    }

    func lookup(_ info: EventInfo) -> EventLookup {
        // Evento importado de pacote não tem identificador: procurar com texto vazio seria um tiro no escuro.
        guard !info.identifier.isEmpty, access == .granted else { return .unavailable }
        guard let event = findEvent(info) else { return .missing }
        guard event.hasRecurrenceRules else { return .found(Self.info(of: event)) }
        // Repetido: o identificador vale para todas as ocorrências e a busca devolve a primeira. Procura a ocorrência do cartão
        // perto da data guardada; se ela saiu do lugar, conta como não encontrada.
        let day: TimeInterval = 86_400
        let predicate = store.predicateForEvents(
            withStart: info.start.addingTimeInterval(-day), end: info.end.addingTimeInterval(day), calendars: nil)
        let match = store.events(matching: predicate).first {
            $0.calendarItemIdentifier == event.calendarItemIdentifier
                && abs($0.startDate.timeIntervalSince(info.start)) < day
        }
        return match.map { .found(Self.info(of: $0)) } ?? .missing
    }

    func open(_ info: EventInfo) {
        if let url = info.calendarURL, NSWorkspace.shared.open(url) { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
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

    private static func info(of event: EKEvent) -> EventInfo {
        EventInfo(
            identifier: event.calendarItemIdentifier,
            externalIdentifier: event.calendarItemExternalIdentifier,
            start: event.startDate,
            end: max(event.endDate, event.startDate),
            isAllDay: event.isAllDay,
            location: event.location.flatMap { $0.isEmpty ? nil : $0 },
            calendarTitle: event.calendar?.title,
            calendarColorHex: EventKitReminders.hex(event.calendar?.cgColor))
    }
}
