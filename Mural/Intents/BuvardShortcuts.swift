import AppIntents

struct BuvardShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: OpenBoardIntent(),
            phrases: ["Abrir mural no \(.applicationName)", "Abrir \(\.$target) no \(.applicationName)"],
            shortTitle: "Abrir Mural", systemImageName: "rectangle.on.rectangle")
        AppShortcut(
            intent: NewBoardIntent(),
            phrases: ["Novo mural no \(.applicationName)", "Criar mural no \(.applicationName)"],
            shortTitle: "Novo Mural", systemImageName: "plus.rectangle")
    }
}
