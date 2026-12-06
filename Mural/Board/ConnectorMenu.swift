import MuralKit
import SwiftUI

/// O menu de contexto de uma ligação: inverter, a ponta de seta, a cor (as mesmas da tinta) e apagar. Sem permissão de edição, as
/// ações aparecem desligadas.
struct ConnectorMenu: View {
    let connector: BoardConnector
    let actions: ConnectorActions

    var body: some View {
        Group {
            Button("Inverter Direção", systemImage: "arrow.left.arrow.right", action: reverse)
                .disabled(!actions.canReverse(connector.id))
            Menu("Ponta") {
                headToggle("Nenhuma", BoardConnector.Head.none)
                headToggle("No Fim", .end)
                headToggle("Nas Duas Pontas", .both)
            }
            Menu("Cor") {
                Toggle("Padrão", isOn: binding(for: nil))
                Divider()
                ForEach(InkPalette.swatches) { swatch in
                    Toggle(isOn: binding(for: swatch.color)) {
                        Label {
                            Text(swatch.name)
                        } icon: {
                            Image(nsImage: InkPalette.swatchImage(for: swatch.color))
                        }
                    }
                    .labelStyle(.titleAndIcon)
                }
            }
            Divider()
            Button("Apagar Ligação", systemImage: "trash", role: .destructive, action: delete)
        }
        .disabled(!actions.canEdit)
    }

    private func headToggle(_ title: LocalizedStringKey, _ head: BoardConnector.Head) -> some View {
        // Como no menu Desenhar: o item marcado é o de agora, e escolher outro é um comando da sessão (com desfazer), não um estado
        // desta view.
        Toggle(title, isOn: Binding(get: { connector.head == head }, set: { _ in actions.setHead(head, connector.id) }))
    }

    private func binding(for color: InkColor?) -> Binding<Bool> {
        Binding(get: { connector.color == color }, set: { _ in actions.setColor(color, connector.id) })
    }

    private func reverse() {
        actions.reverse(connector.id)
    }

    private func delete() {
        actions.delete(connector.id)
    }
}
