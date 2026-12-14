import MuralKit
import SwiftUI

/// Etiqueta com o encaixe em que o arrasto do canto está: a proporção de uma foto ("4:3", "Foto inteira") ou o tamanho de um evento
/// do Calendário ("Grande"). Fica logo depois do canto arrastado, para fora do cartão, enquanto o encaixe dura.
struct ResizeProportionBadge: View {
    let title: String

    /// Distância, em pontos de tela, entre o canto da foto e a etiqueta.
    nonisolated static let gap: CGFloat = 6

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            // Flutua sobre o mural, fora do cartão: é camada de controles, então é vidro (o que fica DENTRO do cartão é conteúdo).
            .glassEffect(.regular, in: .capsule)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// Durante o arrasto do canto de uma foto, mostra a proporção em que o tamanho encaixou e dá um toque no trackpad a cada
    /// encaixe novo. Num trackpad Force Touch o toque é sentido no dedo que arrasta (`.levelChange` só toca no macOS); num mouse,
    /// fica só a etiqueta. A etiqueta fica fora da foto, junto do canto arrastado, e tem o mesmo tamanho na tela em qualquer
    /// zoom, como a alça. No evento do Calendário, que só tem tamanhos prontos, a etiqueta mostra o tamanho do começo ao fim do
    /// arrasto, e o toque vem a cada troca de tamanho (não no começo, quando ainda não houve encaixe novo).
    func resizeProportionFeedback(
        _ proportion: ImageProportion?, calendarSize: CalendarCardSize? = nil, corner: ResizeCorner, zoom: CGFloat,
        onSnap: (() -> Void)? = nil
    ) -> some View {
        let title = proportion?.badgeTitle ?? calendarSize?.title
        return overlay(alignment: corner.alignment) {
            ZStack {
                if let title {
                    ResizeProportionBadge(title: title)
                        .scaleEffect(
                            1 / zoom, anchor: UnitPoint(x: corner.isLeading ? 0 : 1, y: corner.isTop ? 1 : 0)
                        )
                        .transition(.opacity)
                }
            }
            .alignmentGuide(corner.isTop ? .top : .bottom) { dimensions in
                let gap = ResizeProportionBadge.gap / zoom
                return corner.isTop ? dimensions[.bottom] + gap : dimensions[.top] - gap
            }
            .animation(.easeOut(duration: 0.12), value: title)
        }
        .onChange(of: proportion) { old, new in
            guard new != nil, new != old else { return }
            HapticFeedback.play()
            onSnap?()
        }
        .onChange(of: calendarSize) { old, new in
            guard old != nil, new != nil, new != old else { return }
            HapticFeedback.play()
            onSnap?()
        }
    }
}

#if DEBUG
#Preview("Etiqueta da proporção", traits: .fixedLayout(width: 320, height: 220)) {
    HStack(spacing: 40) {
        Theme.sticky(.blue)
            .frame(width: 120, height: 90)
            .resizeProportionFeedback(.fixed(width: 4, height: 3), corner: .bottomTrailing, zoom: 1)
        Theme.sticky(.green)
            .frame(width: 90, height: 120)
            .resizeProportionFeedback(.original, corner: .topLeading, zoom: 1)
    }
    .padding(40)
    .background(Theme.canvas)
}
#endif
