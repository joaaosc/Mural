import SwiftUI

/// O mesmo controle no cartão e na página. Desligar oculta as setas sem apagar a escolha de cada parágrafo.
struct NoteFoldToggle: View {
    static let side: CGFloat = 24

    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Image(systemName: isOn ? "text.line.first.and.arrowtriangle.forward" : "text.alignleft")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isOn ? .primary : .secondary)
                .frame(width: Self.side, height: Self.side)
                .background(.quaternary.opacity(isOn ? 1 : 0), in: .rect(cornerRadius: 6))
                .contentShape(.rect)
        }
        .toggleStyle(.button)
        .buttonStyle(.plain)
        .help(isOn ? "Desativar StretchText nesta nota" : "Ativar StretchText nesta nota")
        .accessibilityLabel(isOn ? "StretchText: ligado" : "StretchText: desligado")
    }
}
