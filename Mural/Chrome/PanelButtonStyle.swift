import SwiftUI

/// O botão com preenchimento (no lugar do `.bordered`) dos painéis cuja rolagem passa pela máscara de dissolução
/// (`dissolvesUnderFixedBars`): a máscara isola a camada e o preenchimento do sistema perde a vibrância, saindo quase preto no
/// escuro (medido em 10/11). Cor com opacidade vale igual no claro e no escuro, como em `SelectionHighlight`.
struct PanelButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(configuration.role == .destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color.primary.opacity(configuration.isPressed ? 0.20 : 0.12), in: .rect(cornerRadius: 8))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect(cornerRadius: 8))
    }
}
