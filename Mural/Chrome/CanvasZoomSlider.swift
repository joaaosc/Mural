import SwiftUI

/// Controle de zoom da barra da janela: um slider e a porcentagem ao lado. Lê o controlador da aba ativa (a barra
/// da janela fica fora do caminho do foco, e o valor de foco da cena não chega até ela); sem mural na frente, ou com
/// uma página ou pasta aberta por cima, fica desabilitado.
struct CanvasZoomSlider: View {
    static let sliderWidth: CGFloat = 120

    let tabs: MuralTabs

    private var zoom: CanvasZoomController? {
        guard let controller = tabs.selected?.session.zoom, controller.isInteractive else { return nil }
        return controller
    }

    private var displayed: CGFloat { zoom?.displayedZoom ?? 1 }
    private var percent: Int { Int((displayed * 100).rounded()) }
    /// O piso da faixa nunca fica acima do zoom atual, para o botão do slider sempre caber nela.
    private var lowerBound: CGFloat { min(zoom?.minimumZoom ?? CanvasZoom.range.lowerBound, displayed) }

    var body: some View {
        HStack(spacing: 8) {
            Slider(
                value: Binding(get: { displayed }, set: { zoom?.setZoom($0) }),
                in: lowerBound...CanvasZoom.range.upperBound
            ) {
                Text("Zoom")
            }
            .labelsHidden()
            .frame(width: Self.sliderWidth)
            .accessibilityIdentifier("toolbar-zoom-slider")
            .accessibilityValue("\(percent)%")

            Text("\(percent)%")
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 40, alignment: .trailing)
                .contentShape(.rect)
                // Clique duplo no número volta ao tamanho real, como o ⌘0 do menu Visualizar.
                .onTapGesture(count: 2) { zoom?.actualSize() }
                .accessibilityLabel("Zoom")
                .accessibilityValue("\(percent)%")
                .accessibilityIdentifier("toolbar-zoom-value")
                .help("Clique duas vezes para voltar a 100%")
        }
        .disabled(zoom == nil)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
    }
}
