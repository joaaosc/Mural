import SwiftUI

/// O mesmo controle no cartão e na página. Desligar oculta as setas sem apagar a escolha de cada parágrafo.
struct NoteFoldToggle: View {
    static let side: CGFloat = 24
    static let minimumScreenSide: CGFloat = 20

    /// Escala aplicada ao botão no cartão para manter a área mínima clicável em zoom baixo.
    static func scale(forZoom zoom: CGFloat) -> CGFloat {
        let safeZoom = zoom.isFinite && zoom > 0 ? zoom : 1
        return max(1, minimumScreenSide / (side * safeZoom))
    }

    /// Dimensão efetiva nas coordenadas do mural (coincide com o espaço que o título do `PaperCard` precisa reservar).
    static func effectiveSide(atZoom zoom: CGFloat) -> CGFloat {
        side * scale(forZoom: zoom)
    }

    @Binding var isOn: Bool
    /// O título da nota, quando há vários destes na tela: sem ele o VoiceOver diria o mesmo em todos os cartões.
    var noteTitle = ""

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
        .accessibilityLabel(noteTitle.isEmpty ? Text(state) : Text("\(Text(state)), \(Text(verbatim: noteTitle))"))
    }

    private var state: LocalizedStringKey { isOn ? "StretchText: ligado" : "StretchText: desligado" }
}
