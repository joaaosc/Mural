/// Escolhe a ponte com o Calendário: a falsa nos testes de interface, a do EventKit no uso normal.
@MainActor
enum CalendarCenter {
    #if DEBUG
    static let shared: any CalendarProviding =
        LaunchConfiguration.isUITesting ? FakeCalendar() : EventKitCalendar()
    #else
    static let shared: any CalendarProviding = EventKitCalendar()
    #endif
}
