import Foundation
import Testing

@testable import Mural

@Suite("Ação do clique no ícone da barra de menus")
struct MenuBarIconActionTests {
    @Test("Os valores gravados não mudam de nome: são o que fica nas preferências da pessoa")
    func storedNamesAreStable() {
        #expect(MenuBarIconAction.storageKey == "menuBarIconAction")
        #expect(MenuBarIconAction.allCases.map(\.rawValue) == ["coverflow", "editor"])
    }

    @Test("O editor é o padrão e a escolha explícita da vitrine continua valendo")
    func storedValueIsReadWithFallback() throws {
        let name = "MenuBarIconActionTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        #expect(MenuBarIconAction.stored(in: defaults) == .editor)
        defaults.set("editor", forKey: MenuBarIconAction.storageKey)
        #expect(MenuBarIconAction.stored(in: defaults) == .editor)
        defaults.set("coverflow", forKey: MenuBarIconAction.storageKey)
        #expect(MenuBarIconAction.stored(in: defaults) == .coverflow)
        defaults.set("outra-coisa", forKey: MenuBarIconAction.storageKey)
        #expect(MenuBarIconAction.stored(in: defaults) == .editor)
    }
}
