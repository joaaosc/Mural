import SwiftUI

/// Controle de zoom da barra da janela: um slider e a porcentagem ao lado. Lê o controlador da aba ativa (a barra
/// da janela fica fora do caminho do foco, e o valor de foco da cena não chega até ela); sem mural na frente, ou com
/// uma página ou pasta aberta por cima, fica desabilitado.
struct CanvasZoomSlider: View {
    static let sliderWidth: CGFloat = 120

    let tabs: MuralTabs

    /// O controlador do mural da aba ativa, mesmo com o controle desabilitado: o número mostrado é sempre o zoom real.
    private var controller: CanvasZoomController? { tabs.selected?.session.zoom }

    /// O zoom só pode mudar com o mural pronto e na frente: sem aba, ainda restaurando a posição, ou com uma página ou
    /// pasta aberta por cima, o slider mostra o zoom e não responde.
    private var isEnabled: Bool {
        guard let session = tabs.selected?.session else { return false }
        return session.restorationPhase == .ready && session.zoom.isInteractive
    }

    private var displayed: CGFloat { controller?.displayedZoom ?? 1 }
    private var percent: Int { Int((displayed * 100).rounded()) }
    /// O piso é sempre o mínimo do mural. Se o zoom salvo está abaixo dele (mural que ganhou cartões, janela que cresceu), o
    /// botão fica preso na ponta esquerda e o número continua mostrando o zoom real; o piso não desce para acompanhá-lo.
    private var lowerBound: CGFloat { controller?.minimumZoom ?? CanvasZoom.range.lowerBound }

    var body: some View {
        HStack(spacing: 8) {
            Slider(
                value: Binding(
                    get: { controller?.sliderZoom ?? lowerBound },
                    // Durante o arrasto o zoom só vai ao canvas; a gravação no estado do mural espera o botão ser solto.
                    set: { controller?.setZoom($0, publishes: false) }),
                in: lowerBound...CanvasZoom.range.upperBound,
                onEditingChanged: { isEditing in
                    if !isEditing { controller?.endZoomAdjustment() }
                }
            ) {
                Text("Zoom")
            }
            .labelsHidden()
            .frame(width: Self.sliderWidth)
            .accessibilityIdentifier("toolbar-zoom-slider")
            .accessibilityValue("\(percent)%")
            .accessibilityAction(named: "Tamanho real") { controller?.actualSize() }

            Text("\(percent)%")
                .monospacedDigit()
                .foregroundStyle(.primary.opacity(0.75))
                .frame(minWidth: 40, alignment: .trailing)
                .contentShape(.rect)
                // Clique duplo no número volta ao tamanho real, como o ⌘0 do menu Visualizar.
                .onTapGesture(count: 2) { if isEnabled { controller?.actualSize() } }
                // O slider já diz o valor: o texto só repetiria a mesma informação para o VoiceOver.
                .accessibilityHidden(true)
                .help("Clique duas vezes para voltar a 100%")
        }
        .disabled(!isEnabled)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
    }
}
