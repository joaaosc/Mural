import SwiftUI

/// O aviso pequeno no centro de baixo do mural enquanto uma ferramenta de desenho está ligada: “Lápis · Esc sai”. O ponteiro
/// muda de papel sem nada no mural dizer isso, e quem acabou de escolher a ferramenta não sabe como sair dela nem que é preciso
/// manter o botão pressionado.
///
/// Não recebe cliques (`allowsHitTesting(false)`): fica por cima do mural sem atrapalhar o desenho.
struct InkStatusHint: View {
    let ink: InkToolbox
    /// Acrescenta ao aviso o estado de uma forma já começada (a frente das formas preenche); vazio, nada muda.
    var pending: String?

    /// Se esta ativação ainda traz o lembrete de manter o botão pressionado. Decidido ao ligar a ferramenta, e não a cada
    /// redesenho, para o texto não mudar no meio do uso.
    @State private var showsHowTo = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let mode = ink.mode {
                let text = InkWording.statusHint(for: mode, showsHowTo: showsHowTo, pending: pending)
                Text(text)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
                    .transition(.opacity)
                    .accessibilityLabel(text)
                    .accessibilityIdentifier("ink-status-hint")
            }
        }
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: ink.isActive)
        // Só a passagem de “nenhuma” para uma ferramenta conta como ativação; trocar de ferramenta não gasta o lembrete.
        .onChange(of: ink.isActive, initial: ink.isActive) { _, isActive in
            if isActive { showsHowTo = InkHowToHint.registerActivation() }
        }
    }
}
