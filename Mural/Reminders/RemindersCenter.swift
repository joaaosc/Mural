/// Escolhe a ponte com o Lembretes: a falsa nos testes de interface, a do EventKit no uso normal.
@MainActor
enum RemindersCenter {
    #if DEBUG
    static let shared: any RemindersProviding =
        LaunchConfiguration.isUITesting ? FakeReminders() : EventKitReminders()
    #else
    static let shared: any RemindersProviding = EventKitReminders()
    #endif
}
