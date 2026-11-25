import Testing

@testable import Mural

/// Os botões sobre o cartão dizem de qual cartão falam, para o VoiceOver e o Controle por Voz.
@Suite("Rótulos dos botões sobre o cartão")
@MainActor
struct CardButtonLabelTests {
    @Test("Tocar e pausar levam o título do cartão; sem título, só a ação")
    func playAndPause() {
        #expect(CardButtonLabel.action("Tocar", title: "Faixa 1") == "Tocar Faixa 1")
        #expect(CardButtonLabel.action("Pausar", title: "Faixa 1") == "Pausar Faixa 1")
        #expect(CardButtonLabel.action("Tocar", title: "") == "Tocar")
    }

    @Test("O lembrete diz qual lembrete marca ou reabre")
    func reminder() {
        #expect(CardButtonLabel.reminderToggle(title: "Comprar pão", isCompleted: false) == "Marcar Comprar pão como concluído")
        #expect(CardButtonLabel.reminderToggle(title: "Comprar pão", isCompleted: true) == "Reabrir Comprar pão")
        #expect(CardButtonLabel.reminderToggle(title: "", isCompleted: false) == "Marcar como concluído")
        #expect(CardButtonLabel.reminderToggle(title: "", isCompleted: true) == "Reabrir")
    }
}
