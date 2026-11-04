import SwiftUI

/// O aviso pequeno no centro de baixo do mural enquanto uma ferramenta de desenho está ligada: “Lápis · Esc sai”. O ponteiro
/// muda de papel sem nada no mural dizer isso, e quem acabou de escolher a ferramenta não sabe como sair dela nem que é preciso
/// manter o botão pressionado.
///
/// Não recebe cliques (`allowsHitTesting(false)`): fica por cima do mural sem atrapalhar o desenho.
struct InkStatusHint: View {
    let ink: InkToolbox

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let mode = ink.mode {
                // O lembrete de manter o botão pressionado é decidido pela caixa de ferramentas ao ligar a ferramenta (não a
                // cada redesenho). Com uma forma nas alças o aviso diz como ajustá-la e concluí-la; ele só lê se há forma, e
                // não a forma, para arrastar uma alça não refazer o aviso.
                let pending = ink.hasPendingShape ? InkWording.pendingShapeHint : nil
                let text = InkWording.statusHint(for: mode, showsHowTo: ink.showsHowToHint, pending: pending)
                Text(text)
                    .font(.callout)
                    // Rótulo e id no próprio texto, antes do vidro: o vidro embrulha o conteúdo num contêiner que não chega à
                    // acessibilidade, e o aviso sumia para o VoiceOver e para os testes.
                    .accessibilityLabel(text)
                    .accessibilityIdentifier("ink-status-hint")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
                    // O vão até a barra de criar só existe com o aviso à mostra: sem ferramenta a barra fica onde sempre esteve.
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: ink.isActive)
    }
}
