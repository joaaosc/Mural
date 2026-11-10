import Foundation
import Testing

@testable import Mural

@Suite("Nível dos efeitos visuais")
struct VisualEffectsLevelTests {
    @Test("Os valores gravados não mudam de nome: são o que fica nas preferências da pessoa")
    func storedNamesAreStable() {
        #expect(VisualEffectsLevel.storageKey == "visualEffectsLevel")
        #expect(VisualEffectsLevel.allCases.map(\.rawValue) == ["full", "subtle", "off"])
    }

    @Test("Transitórios valem em completos e sutis; Reduzir movimento os desliga")
    func transientEffects() {
        #expect(VisualEffectsLevel.full.allowsTransient(reduceMotion: false))
        #expect(VisualEffectsLevel.subtle.allowsTransient(reduceMotion: false))
        #expect(!VisualEffectsLevel.off.allowsTransient(reduceMotion: false))
        #expect(!VisualEffectsLevel.full.allowsTransient(reduceMotion: true))
    }

    @Test("De fundo só no nível completo, com movimento permitido e fora da economia de energia")
    func ambientEffects() {
        #expect(VisualEffectsLevel.full.allowsAmbient(reduceMotion: false, lowPower: false))
        #expect(!VisualEffectsLevel.subtle.allowsAmbient(reduceMotion: false, lowPower: false))
        #expect(!VisualEffectsLevel.full.allowsAmbient(reduceMotion: true, lowPower: false))
        #expect(!VisualEffectsLevel.full.allowsAmbient(reduceMotion: false, lowPower: true))
    }

    @Test("Valor ausente ou desconhecido vale o padrão")
    func unknownStoredValueFallsBack() throws {
        let name = "VisualEffectsLevelTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(VisualEffectsLevel.stored(in: defaults) == .full)
        defaults.set("exagerado", forKey: VisualEffectsLevel.storageKey)
        #expect(VisualEffectsLevel.stored(in: defaults) == .full)
        defaults.set("subtle", forKey: VisualEffectsLevel.storageKey)
        #expect(VisualEffectsLevel.stored(in: defaults) == .subtle)
    }
}
