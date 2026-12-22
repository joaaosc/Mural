import SwiftUI

/// O desenho do cartão de áudio (240 × 120): título e duração em cima e, embaixo, a forma de onda da gravação. Sem a forma de onda
/// (calculando, arquivo que não abre ou ausente) o símbolo vem ao lado do texto, como sempre foi.
struct AudioCardFace: View {
    let title: String
    let duration: TimeInterval?
    let peaks: [Float]?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if peaks == nil {
                    Image(systemName: "waveform")
                        .font(.system(size: 30))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)
                        .frame(width: 36)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(CardType.title)
                        .lineLimit(2)
                        .truncationMode(.middle)
                    if let duration {
                        Text(NowPlayingTime.format(duration))
                            .font(CardType.caption.monospacedDigit())
                            .foregroundStyle(Theme.cardMetadata)
                    }
                }
                // Espaço do botão de tocar, que o `CardButton` põe por cima.
                Spacer(minLength: 34)
            }
            if let peaks {
                // Embaixo, na largura útil e sem passar sob o botão de tocar; com título de duas linhas ainda cabe nos 100 pt.
                Spacer(minLength: 4)
                AudioWaveformBars(peaks: peaks)
                    .frame(height: 20)
                    .padding(.trailing, 34)
            }
        }
        .frame(maxHeight: .infinity)
        .paperSheet()
    }
}

#if DEBUG
/// Picos fixos para as prévias: trechos fortes e fracos, como uma fala com pausas.
private let previewPeaks: [Float] = (0..<AudioWaveform.barCount).map { index in
    let x = Double(index)
    return Float(0.1 + 0.9 * abs(sin(x * 0.55) * cos(x * 0.17 + 0.6)))
}

private struct AudioCardFacePreview: View {
    var body: some View {
        VStack(spacing: 20) {
            AudioCardFace(title: "Reunião de projeto", duration: 187, peaks: previewPeaks)
                .frame(width: 240, height: 120)
            AudioCardFace(title: "Entrevista com a equipe de produto, versão final revisada", duration: 3_725, peaks: previewPeaks)
                .frame(width: 240, height: 120)
            AudioCardFace(title: "Calculando ou ilegível", duration: 42, peaks: nil)
                .frame(width: 240, height: 120)
        }
        .padding(30)
        .background(Theme.canvas)
    }
}

// Claro e escuro pelas variantes de aparência da prévia.
#Preview("Cartão de áudio", traits: .fixedLayout(width: 300, height: 380)) {
    AudioCardFacePreview()
}
#endif
