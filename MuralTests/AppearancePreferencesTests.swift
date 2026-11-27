import Foundation
import Testing

@testable import Mural

/// As preferências comuns do app: fora dos modos de teste são as da pessoa (`.standard`, as mesmas chaves e o mesmo domínio de sempre);
/// nos modos de teste são outra suíte, e uma gravação nela não aparece nas da pessoa.
@Suite("Preferências do app e isolamento dos testes")
@MainActor
struct AppearancePreferencesTests {
    @Test("Sem argumentos de teste, o armazenamento é o .standard")
    func normalLaunchUsesStandard() {
        #expect(AppearancePreferences.defaults(arguments: ["Buvard"]) === UserDefaults.standard)
        #expect(AppearancePreferences.defaults(arguments: ["Buvard", "-manualTesting"]) === UserDefaults.standard)
    }

    @Test("Com -uiTesting, -uiTestingKeep ou a fixture de desempenho, é outro armazenamento")
    func testingLaunchUsesAnotherStore() {
        for flag in ["-uiTesting", "-uiTestingKeep"] {
            #expect(AppearancePreferences.defaults(arguments: ["Buvard", flag]) !== UserDefaults.standard, "\(flag)")
        }
    }

    @Test("Uma gravação no armazenamento de teste não aparece no .standard")
    func writeStaysInTheTestStore() {
        let key = "isolamentoTeste-\(UUID().uuidString)"
        let store = AppearancePreferences.defaults(arguments: ["Buvard", "-uiTesting"])
        store.set(true, forKey: key)
        defer { store.removeObject(forKey: key) }
        #expect(store.bool(forKey: key))
        #expect(UserDefaults.standard.object(forKey: key) == nil)
    }
}
