import MuralKit
import SwiftUI

/// O aviso pequeno no centro de baixo do mural enquanto uma ferramenta de desenho está ligada: “Lápis · desliga ao soltar · ⇧ mantém”. O ponteiro
/// muda de papel sem nada no mural dizer isso, e quem acabou de escolher a ferramenta não sabe como sair dela nem que é preciso
/// manter o botão pressionado.
///
/// Não recebe cliques (`allowsHitTesting(false)`): fica por cima do mural sem atrapalhar o desenho.
struct InkStatusHint: View {
    let ink: InkToolbox

    /// A altura que o aviso ocupa acima da barra de criar (texto, vão de 6 pt em cima e embaixo e 8 pt até a barra), para o
    /// encaixe da ponta de uma curva continuada não nascer embaixo dele.
    static let reservedHeight: CGFloat = 40

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let mode = ink.mode {
                // O lembrete de manter o botão pressionado é decidido pela caixa de ferramentas ao ligar a ferramenta (não a
                // cada redesenho). Com uma forma nas alças o aviso diz como ajustá-la e concluí-la; ele só lê se há forma, e
                // não a forma, para arrastar uma alça não refazer o aviso. A forma nas alças é sempre a da ferramenta ligada
                // (trocar de forma conclui a anterior): na curva, Return continua.
                // O texto muda por um Bool que só vira no começo, no fim e no teto de trechos, não a cada passo de arrasto.
                let continues = mode == .shape(.curve) && ink.canContinuePendingCurve
                let pendingHint = continues ? InkWording.pendingCurveHint : InkWording.pendingShapeHint
                let pending = ink.hasPendingShape ? pendingHint : nil
                let text = InkWording.statusHint(for: mode, showsHowTo: ink.showsHowToHint, pending: pending)
                Text(text)
                    .font(.callout)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .glassEffect(.regular, in: .capsule)
                    // Um elemento só, com o texto no RÓTULO (como o cartão de instrução da barra lateral): o vidro embrulha o
                    // texto num contêiner próprio, e só o rótulo de um elemento montado aqui fora chega ao VoiceOver e aos testes.
                    .accessibilityElement(children: .ignore)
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
