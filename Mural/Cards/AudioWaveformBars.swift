import SwiftUI

/// As barras da forma de onda de uma gravação: estáticas (desenhadas uma vez), centradas na vertical e na cor de destaque.
/// Decorativas: o cartão já se descreve pelo nome, então o desenho fica fora da acessibilidade.
struct AudioWaveformBars: View {
    /// Alturas de 0 a 1, uma por barra (`AudioWaveform.peaks(ofWindows:)`).
    let peaks: [Float]

    var body: some View {
        let peaks = peaks
        Canvas { context, size in
            guard !peaks.isEmpty else { return }
            // Cada barra tem uma fatia da largura e usa 60 % dela; a altura nunca é menor que a largura (no mínimo, um ponto).
            let slot = size.width / Double(peaks.count)
            let width = slot * 0.6
            var bars = Path()
            for (index, peak) in peaks.enumerated() {
                let height = max(width, Double(peak) * size.height)
                bars.addRoundedRect(
                    in: CGRect(x: slot * Double(index) + (slot - width) / 2, y: (size.height - height) / 2, width: width, height: height),
                    cornerSize: CGSize(width: width / 2, height: width / 2))
            }
            context.fill(bars, with: .foreground)
        }
        .foregroundStyle(.tint)
        .accessibilityHidden(true)
    }
}
