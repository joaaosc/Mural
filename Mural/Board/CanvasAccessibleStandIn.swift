import SwiftUI

/// Quanto do mural entra na árvore de acessibilidade, conforme quem a lê.
///
/// Qualquer cliente de acessibilidade conectado (o XCTest, o Controle por Voz, um gerenciador de janelas, um lançador) liga
/// `accessibilityEnabled`. Só o VoiceOver e o Controle por Botão percorrem o mural item a item, inclusive o que está fora da
/// tela: para eles, todos os cartões ficam montados. Para os outros, montar o mural inteiro custava o processador e a memória de
/// todos os cartões sem ganho nenhum: o recorte volta a valer, e o que fica fora dele vira um elemento leve
/// (`CanvasAccessibleStandIn`), para o item continuar existindo na árvore.
enum CanvasAccessibilityMode: Equatable {
    /// Sem acessibilidade: só o recorte.
    case culled
    /// Outro cliente de acessibilidade: o recorte, e um elemento leve no lugar de cada item de fora dele.
    case standIns
    /// VoiceOver ou Controle por Botão: todos os itens montados por inteiro.
    case everything

    init(accessibilityEnabled: Bool, voiceOver: Bool, switchControl: Bool) {
        if voiceOver || switchControl {
            self = .everything
        } else if accessibilityEnabled {
            self = .standIns
        } else {
            self = .culled
        }
    }

    /// Todos os itens entram na árvore, inteiros ou como elementos leves: é o `forceAll` do recorte.
    var keepsEveryItem: Bool { self != .culled }
}

/// Um cartão ou texto livre fora do recorte, no modo `CanvasAccessibilityMode.standIns`. Fica no lugar e no tamanho do item, com
/// o mesmo rótulo (e o traço de botão, no cartão), para o cliente de acessibilidade saber que ele existe. Não desenha nada nem
/// recebe clique, gesto ou menu. O pedido padrão de acessibilidade (o "clique" de quem não usa o ponteiro) leva o mural até o
/// item; lá o recorte o inclui, e o item de verdade toma o lugar deste.
///
/// Sem estado, sem ambiente e sem fecho guardado: com os mesmos valores, o SwiftUI nem reavalia o corpo.
struct CanvasAccessibleStandIn: View {
    let label: String
    /// O cartão é um botão; o texto livre, não.
    let isButton: Bool
    /// O quadro do item, em pontos do mural.
    let frame: CGRect
    let zoom: CanvasZoomController

    var body: some View {
        Color.clear
            .frame(width: frame.width, height: frame.height)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(isButton ? .isButton : [])
            // O mesmo caminho do clique num resultado da busca: o centro do item no meio da área útil.
            .accessibilityAction { zoom.scroll(toCenter: CGPoint(x: frame.midX, y: frame.midY)) }
            .offset(x: frame.minX, y: frame.minY)
    }
}
