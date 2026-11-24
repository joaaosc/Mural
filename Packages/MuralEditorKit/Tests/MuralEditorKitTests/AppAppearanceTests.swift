import AppKit
import Foundation
import Testing

@testable import MuralEditorKit

@MainActor
@Suite("Aparência do app")
struct AppAppearanceTests {
    // Cada teste usa preferências só suas (nome aleatório), apagadas no fim: nada vaza para o app de verdade.

    @Test("Sem escolha gravada, segue o macOS")
    func missingChoiceIsAutomatic() throws {
        let name = "AppAppearanceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(AppAppearance.stored(in: defaults) == .automatic)
    }

    @Test("Valor desconhecido (de outra versão) volta a seguir o macOS")
    func unknownChoiceIsAutomatic() throws {
        let name = "AppAppearanceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("sépia", forKey: AppAppearance.storageKey)
        #expect(AppAppearance.stored(in: defaults) == .automatic)
    }

    @Test("A escolha gravada é lida pelo nome", arguments: AppAppearance.allCases)
    func storedChoiceRoundTrips(_ choice: AppAppearance) throws {
        let name = "AppAppearanceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(choice.rawValue, forKey: AppAppearance.storageKey)
        #expect(AppAppearance.stored(in: defaults) == choice)
    }

    @Test("Clara e Escura fixam a aparência do AppKit; Automática devolve ao macOS")
    func appKitAppearance() {
        #expect(AppAppearance.automatic.appearance == nil)
        #expect(AppAppearance.light.appearance?.name == .aqua)
        #expect(AppAppearance.dark.appearance?.name == .darkAqua)
    }

    @Test("Os nomes gravados são contrato: o auxiliar lê o que o Buvard grava")
    func rawValuesAreStable() {
        #expect(AppAppearance.storageKey == "appAppearance")
        #expect(AppAppearance.allCases.map(\.rawValue) == ["automatic", "light", "dark"])
    }
}
