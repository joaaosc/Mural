import MuralKit
import SwiftUI

/// Cartão de áudio (240 × 88): forma de onda da gravação (ou o símbolo, enquanto ela não está pronta), nome do arquivo e duração.
/// O botão de tocar fica por fora, no `CardButton` (botão dentro do botão do cartão não recebe o clique). O desenho é o
/// `AudioCardFace`; aqui ficam a leitura do arquivo e o que sobe ao `CardButton`.
struct AudioCard: View {
    let url: URL?
    let title: String

    @State private var duration: TimeInterval?
    /// O arquivo sumiu; sobe ao `CardButton`, que esmaece o cartão e mostra a faixa de aviso.
    @State private var isMissing = false
    /// Os picos da gravação; `nil` enquanto calcula ou se o arquivo não dá para ler (o cartão mostra o símbolo).
    @State private var peaks: [Float]?

    var body: some View {
        AudioCardFace(title: title, duration: duration, peaks: peaks)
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
            // Tarefa à parte e de prioridade baixa: a duração (texto do cartão) não espera a leitura da onda, e sair da tela cancela.
            .task(id: url, priority: .utility) { await loadPeaks() }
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

    /// Mostra já a forma de onda guardada (o cartão que reaparece não pisca o símbolo) e confirma ou calcula em segundo plano.
    private func loadPeaks() async {
        guard let url else { return }
        peaks = AudioWaveformCache.shared.cachedPeaks(for: url)
        let result = await AudioWaveformCache.shared.peaks(for: url)
        // Tarefa cancelada (o cartão saiu da tela ou o arquivo mudou): o resultado não é mais deste cartão.
        guard !Task.isCancelled else { return }
        peaks = result
    }
}
