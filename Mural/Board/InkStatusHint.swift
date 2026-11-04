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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let mode = ink.mode {
                // O lembrete de manter o botão pressionado é decidido pela caixa de ferramentas ao ligar a ferramenta (não a
                // cada redesenho), e o texto não muda no meio do uso.
                let text = InkWording.statusHint(for: mode, showsHowTo: ink.showsHowToHint, pending: pending)
                Text(text)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
                    .accessibilityLabel(text)
                    .accessibilityIdentifier("ink-status-hint")
                    // O vão até a barra de criar só existe com o aviso à mostra: sem ferramenta a barra fica onde sempre esteve.
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: ink.isActive)
    }
}
