import Testing

@testable import Mural

/// A camada de um efeito transitório só se vê enquanto a luz toca; antes e depois ela fica invisível (e sai da árvore).
@Suite("Camada dos efeitos transitórios")
struct TransientLayerTests {
    @Test("A luz só se vê dentro de 0 a duration, sem contar as pontas")
    func visibleOnlyWhileTheEffectPlays() {
        #expect(!TransientLayerPhase.isVisible(at: -0.1, duration: 0.4))
        #expect(!TransientLayerPhase.isVisible(at: 0, duration: 0.4))
        #expect(TransientLayerPhase.isVisible(at: 0.2, duration: 0.4))
        #expect(!TransientLayerPhase.isVisible(at: 0.4, duration: 0.4))
        #expect(!TransientLayerPhase.isVisible(at: 0.4 + TransientLayerPhase.tail, duration: 0.4))
    }

    @Test("A folga até a camada sair da árvore é curta")
    func tailIsShort() {
        #expect(TransientLayerPhase.tail > 0)
        #expect(TransientLayerPhase.tail <= 0.1)
    }

    @Test("Cada nível dos Ajustes tem uma frase de explicação própria")
    func everyLevelHasItsOwnExplanation() {
        let phrases = VisualEffectsLevel.allCases.map(\.explanation)
        #expect(phrases.allSatisfy { !$0.isEmpty })
        #expect(Set(phrases).count == VisualEffectsLevel.allCases.count)
    }
}
