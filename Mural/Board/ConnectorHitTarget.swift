import MuralKit
import SwiftUI

/// A área de clique de uma ligação: transparente, do formato do traço engrossado para 10 pt (a linha de 2 pt seria difícil de
/// acertar), com o menu de contexto e o elemento de acessibilidade da ligação. O desenho fica no `ConnectorCanvas`, por baixo.
///
/// Não entra no Tab do teclado: os cartões continuam sendo as paradas do mural, e a leitura de tela chega à ligação pelo elemento.
struct ConnectorHitTarget: View {
    let line: ConnectorGeometry.Line
    let label: String
    let isSelected: Bool
    let actions: ConnectorActions

    /// A largura da área de clique, em pontos do mural. Fora do ator principal: a forma pode ser pedida de qualquer fila.
    nonisolated static let hitWidth: CGFloat = 10

    var body: some View {
        let bounds = line.segment.bounds.insetBy(dx: -Self.hitWidth, dy: -Self.hitWidth)
        let shape = ConnectorHitShape(
            start: CGPoint(x: line.segment.start.x - bounds.minX, y: line.segment.start.y - bounds.minY),
            end: CGPoint(x: line.segment.end.x - bounds.minX, y: line.segment.end.y - bounds.minY))
        Button(action: select) {
            Color.clear
                .frame(width: bounds.width, height: bounds.height)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focusable(false)
        .contextMenu {
            ConnectorMenu(connector: line.connector, actions: actions)
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("board-connector")
        .accessibilityActions {
            if actions.canEdit {
                Button("Apagar Ligação", action: delete)
                if actions.canReverse(line.id) { Button("Inverter Direção", action: reverse) }
            }
        }
        .offset(x: bounds.minX, y: bounds.minY)
    }

    private func select() {
        actions.select(line.id)
    }

    private func delete() {
        actions.delete(line.id)
    }

    private func reverse() {
        actions.reverse(line.id)
    }
}

/// O traço engrossado de uma ligação, no espaço da área de clique.
private nonisolated struct ConnectorHitShape: Shape {
    let start: CGPoint
    let end: CGPoint

    func path(in rect: CGRect) -> Path {
        var line = Path()
        line.move(to: start)
        line.addLine(to: end)
        return line.strokedPath(StrokeStyle(lineWidth: ConnectorHitTarget.hitWidth, lineCap: .round))
    }
}
