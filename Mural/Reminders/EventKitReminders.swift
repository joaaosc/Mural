import AppKit
import EventKit
import Foundation
import MuralKit
import Observation

/// Ponte real com o app Lembretes, pelo EventKit.
@MainActor
@Observable
final class EventKitReminders: RemindersProviding {
    struct ReminderNotFound: Error {}

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NotificationCenter.ObservationToken?
    private(set) var changeCount = 0
    /// A permissão como o último aviso do app a deixou, e o que quem lê `access` (as faces dos cartões) acompanha: muda só quando
    /// a permissão muda. O contador sobe a cada lembrete mexido, e lido ali refazia os cartões a cada aviso.
    private var observedAccess: RemindersAccess

    init() {
        observedAccess = Self.map(EKEventStore.authorizationStatus(for: .reminder))
        observer = NotificationCenter.default.addObserver(of: store, for: .changed) { [weak self] _ in
            self?.noteChange()
        }
    }

    var access: RemindersAccess {
        _ = observedAccess
        return Self.map(EKEventStore.authorizationStatus(for: .reminder))
    }

    private func noteChange() {
        changeCount += 1
        let current = Self.map(EKEventStore.authorizationStatus(for: .reminder))
        if current != observedAccess { observedAccess = current }
    }

    private static func map(_ status: EKAuthorizationStatus) -> RemindersAccess {
        switch status {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        default: .denied
        }
    }

    func requestAccess() async -> RemindersAccess {
        _ = try? await store.requestFullAccessToReminders()
        noteChange()
        return access
    }

    private let queries = ReminderQueries()

    func lists() async -> [ReminderList] {
        guard access == .granted else { return [] }
        return await queries.lists()
    }

    func reminders(inList listID: String, includingCompleted: Bool) async throws -> [ReminderSnapshot] {
        guard access == .granted else { return [] }
        return try await queries.reminders(inList: listID, includingCompleted: includingCompleted)
    }

    func lookup(_ snapshot: ReminderSnapshot) async -> ReminderLookup {
        guard !snapshot.isDetached, access == .granted else { return .unavailable }
        return await queries.lookup(snapshot)
    }

    func setCompleted(_ completed: Bool, for snapshot: ReminderSnapshot) async throws -> ReminderSnapshot {
        guard !snapshot.isDetached, access == .granted else { throw ReminderNotFound() }
        return try await queries.setCompleted(completed, for: snapshot)
    }

    func open(_ snapshot: ReminderSnapshot) {
        guard !snapshot.isDetached else { return }
        if let url = URL(string: "x-apple-reminderkit://REMCDReminder/\(snapshot.identifier)"),
            NSWorkspace.shared.open(url)
        {
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Reminders.app"))
    }

    func openNativeApp() {
        if !AppleAppCatalog.openApp(bundleID: "com.apple.reminders") {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Reminders.app"))
        }
    }

    /// Converte fora do Main Actor: é chamada pela fila de fundo do EventKit.
    nonisolated static func snapshot(of reminder: EKReminder) -> ReminderSnapshot {
        let components = reminder.dueDateComponents
        let calendar = components?.calendar ?? Calendar.current
        return ReminderSnapshot(
            identifier: reminder.calendarItemIdentifier,
            externalIdentifier: reminder.calendarItemExternalIdentifier,
            title: reminder.title ?? "",
            notes: reminder.notes,
            dueDate: components.flatMap { calendar.date(from: $0) },
            dueHasTime: components?.hour != nil,
            isCompleted: reminder.isCompleted,
            completionDate: reminder.completionDate,
            priority: reminder.priority,
            listTitle: reminder.calendar?.title ?? "",
            listColorHex: reminder.calendar.flatMap { hex($0.cgColor) },
            url: reminder.url)
    }

    nonisolated static func hex(_ color: CGColor?) -> String? {
        guard let color, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let srgb = color.converted(to: space, intent: .defaultIntent, options: nil),
            let c = srgb.components, c.count >= 3, c.prefix(3).allSatisfy(\.isFinite)
        else { return nil }
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c[0]), byte(c[1]), byte(c[2]))
    }
}

private actor ReminderQueries {
    private lazy var store = EKEventStore()

    func lists() -> [ReminderList] {
        return store.calendars(for: .reminder).map {
            ReminderList(id: $0.calendarIdentifier, title: $0.title, colorHex: EventKitReminders.hex($0.cgColor))
        }
    }

    func reminders(inList listID: String, includingCompleted: Bool) async throws -> [ReminderSnapshot] {
        guard let calendar = store.calendar(withIdentifier: listID) else { throw EventKitReminders.ReminderNotFound() }
        let predicate = store.predicateForReminders(in: [calendar])
        let store = self.store
        let fetched: [ReminderSnapshot]? = await withCheckedContinuation { continuation in
            // O EventKit chama a closure numa fila de fundo: nada isolado ao Main Actor aqui.
            store.fetchReminders(matching: predicate) { @Sendable reminders in
                continuation.resume(returning: reminders?.map { EventKitReminders.snapshot(of: $0) })
            }
        }
        // `nil` é leitura que falhou; sem lembretes o EventKit devolve lista vazia.
        guard let all = fetched else { throw EventKitReminders.ReminderNotFound() }
        return includingCompleted ? all : all.filter { !$0.isCompleted }
    }

    func lookup(_ snapshot: ReminderSnapshot) async -> ReminderLookup {
        guard let reminder = findReminder(snapshot) else { return .missing }
        return .found(EventKitReminders.snapshot(of: reminder))
    }

    func setCompleted(_ completed: Bool, for snapshot: ReminderSnapshot) async throws -> ReminderSnapshot {
        guard let reminder = findReminder(snapshot) else { throw EventKitReminders.ReminderNotFound() }
        reminder.isCompleted = completed
        try store.save(reminder, commit: true)
        return EventKitReminders.snapshot(of: reminder)
    }

    // MARK: Apoio

    /// Procura pelo identificador local; se ele se perdeu numa sincronização completa, pelo externo.
    private func findReminder(_ snapshot: ReminderSnapshot) -> EKReminder? {
        if !snapshot.identifier.isEmpty, let reminder = store.calendarItem(withIdentifier: snapshot.identifier) as? EKReminder {
            return reminder
        }
        if let external = snapshot.externalIdentifier {
            return store.calendarItems(withExternalIdentifier: external).lazy.compactMap { $0 as? EKReminder }.first
        }
        return nil
    }
}
