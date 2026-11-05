import SwiftUI
import Testing

@testable import Mural

@Suite("Faixa de alvo não encontrado")
@MainActor
struct MissingTargetBadgeTests {
    @Test("A faixa monta com a mensagem sem falhar e o modificador aceita nil")
    func builds() {
        _ = Color.clear.missingTarget(nil) {}
        _ = Color.clear.missingTarget("Arquivo não encontrado") {}
        _ = MissingTargetStrip(message: "Arquivo não encontrado") {}.body
    }

    @Test("A preferência soma com OU")
    func preference() {
        var value = false
        CardTargetMissingKey.reduce(value: &value) { true }
        #expect(value)
        CardTargetMissingKey.reduce(value: &value) { false }
        #expect(value)
    }
}
