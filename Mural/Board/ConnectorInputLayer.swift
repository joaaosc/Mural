import MuralKit
import SwiftUI

/// O gesto da ferramenta Ligar Cartões, por cima do mural (no lugar da `InkInputLayer`): o arrasto começa num cartão, mostra a
/// linha até o ponteiro e realça o cartão que receberia a ligação; soltar sobre outro cartão liga os dois. Soltar no vazio ou no
/// próprio cartão desiste sem aviso: o domínio só é chamado com dois cartões diferentes.
///
/// Cobre também a folga à esquerda e acima da origem, como a camada da tinta, para o arrasto que passa por ali não cair no mural.
struct ConnectorInputLayer: View {
    /// Um cartão solto que a ferramenta acerta, com o quadro mostrado agora, em pontos do mural.
    struct Target: Equatable {
        let id: UUID
        let frame: CGRect
    }

    /// Os cartões soltos de baixo para cima: o último que contém o ponto é o que está por cima.
    let targets: [Target]
    let slack: CGFloat
    let contentSize: CGSize
    let zoom: CGFloat
    /// O espaço de coordenadas do mural, em pontos do mural (sem o zoom).
    let coordinateSpace: String
    let onConnect: (UUID, UUID) -> Void

    /// O arrasto em andamento, que começou num cartão; some quando o gesto acaba (e com a camada, ao trocar de ferramenta).
    /// `@GestureState` volta a `nil` também quando o sistema cancela o gesto, caso em que o `onEnded` não roda: com `@State` a linha
    /// ficava na tela e o arrasto seguinte partia do cartão antigo.
    @GestureState private var drag: ConnectorDrag?

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .frame(width: contentSize.width + slack, height: contentSize.height + slack)
            .offset(x: -slack, y: -slack)
            .gesture(gesture)
            .overlay(alignment: .topLeading) {
                if let drag {
                    ConnectorDragPreview(
                        start: drag.start.frame, candidate: candidate(for: drag)?.frame, pointer: drag.pointer, zoom: zoom)
                }
            }
            .accessibilityHidden(true)
    }

    private var gesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(coordinateSpace))
            .updating($drag) { value, state, _ in
                if let current = state {
                    state = ConnectorDrag(start: current.start, pointer: value.location)
                } else if let start = target(at: value.startLocation) {
                    state = ConnectorDrag(start: start, pointer: value.location)
                }
            }
            .onEnded { value in
                guard let start = target(at: value.startLocation), let end = target(at: value.location), end.id != start.id else {
                    return
                }
                onConnect(start.id, end.id)
            }
    }

    /// O cartão sob o ponteiro que receberia a ligação; o próprio cartão de onde o arrasto saiu não conta.
    private func candidate(for drag: ConnectorDrag) -> Target? {
        guard let target = target(at: drag.pointer), target.id != drag.start.id else { return nil }
        return target
    }

    /// O cartão de cima que contém o ponto.
    private func target(at point: CGPoint) -> Target? {
        targets.last { $0.frame.contains(point) }
    }
}

/// O arrasto da ferramenta de ligar: o cartão de onde saiu e o ponteiro agora, em pontos do mural.
private struct ConnectorDrag: Equatable {
    let start: ConnectorInputLayer.Target
    let pointer: CGPoint
}
