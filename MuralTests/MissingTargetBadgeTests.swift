import SwiftUI
import Testing

@testable import Mural

@Suite("Faixa de alvo não encontrado")
@MainActor
struct MissingTargetBadgeTests {
    @Test("A faixa monta e o esmaecimento aceita os dois estados")
    func builds() {
        _ = Color.clear.dimmedWhenMissing(false)
        _ = Color.clear.dimmedWhenMissing(true)
        _ = MissingTargetStrip(message: "Arquivo não encontrado") {}.body
    }

    @Test("O botão de apagar tem id e rótulo com a mensagem; sem mensagem, seletor ou com ele aberto, a faixa não aparece")
    func stripRules() {
        #expect(MissingTargetStrip.deleteIdentifier == "card-missing-delete")
        #expect(MissingTargetStrip.deleteLabel(for: "Arquivo não encontrado") == "Apagar cartão: Arquivo não encontrado")
        #expect(MissingTargetStrip.isShown(message: "x", hasSelector: true, selectorIsActive: false))
        #expect(!MissingTargetStrip.isShown(message: nil, hasSelector: true, selectorIsActive: false))
        #expect(!MissingTargetStrip.isShown(message: "x", hasSelector: false, selectorIsActive: false))
        #expect(!MissingTargetStrip.isShown(message: "x", hasSelector: true, selectorIsActive: true))
    }

    @Test("A duração do áudio sobe pela preferência, a última leitura vence")
    func durationPreference() {
        var value: TimeInterval?
        CardAudioDurationKey.reduce(value: &value) { 12 }
        #expect(value == 12)
        CardAudioDurationKey.reduce(value: &value) { nil }
        #expect(value == 12)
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
