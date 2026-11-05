import MuralKit
import SwiftUI

/// Cartão de áudio (240 × 88): onda grande, nome do arquivo e duração. O botão de tocar fica por fora, no `CardButton`
/// (botão dentro do botão do cartão não recebe o clique).
struct AudioCard: View {
    let url: URL?
    let title: String

    @State private var duration: TimeInterval?
    /// O arquivo sumiu; sobe ao `CardButton`, que esmaece o cartão e mostra a faixa de aviso.
    @State private var isMissing = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 30))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
                .frame(width: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(2)
                    .truncationMode(.middle)
                if let duration {
                    Text(NowPlayingTime.format(duration))
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            // Espaço do botão de tocar, que o `CardButton` põe por cima.
            Spacer(minLength: 34)
        }
        .paperSheet()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .dimmedWhenMissing(isMissing)
        // Sobem ao `CardButton`: o aviso da faixa, o valor de acessibilidade e a ausência do botão de tocar.
        .preference(key: CardTargetMissingKey.self, value: isMissing)
        .preference(key: CardAudioDurationKey.self, value: duration)
        .task(id: url) {
            guard let url else { return }
            if let cached = AudioDurationCache.shared.cachedState(for: url) { apply(cached) }
            apply(await AudioDurationCache.shared.state(for: url))
        }
    }

    private func apply(_ state: AudioFileState) {
        switch state {
        case .missing:
            isMissing = true
            duration = nil
        case .ready(let value):
            isMissing = false
            duration = value
        }
    }
}
