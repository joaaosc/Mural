import SwiftUI

/// Página de um áudio: título, duração, play/pausa grande e a barra de tempo.
struct AudioDetailView: View {
    let itemID: UUID
    let url: URL?
    let title: String
    let owner: ObjectIdentifier
    let onFailure: () -> Void

    @State private var duration: TimeInterval?
    @State private var isMissing = false

    private var player: AudioPlaybackController { .shared }

    var body: some View {
        if isMissing {
            ContentUnavailableView("Áudio não encontrado", systemImage: "exclamationmark.triangle")
                .task(id: url) { await load() }
        } else {
            VStack(spacing: 20) {
                Image(systemName: "waveform")
                    .font(.system(size: 72))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text(title).font(.title2.weight(.semibold)).lineLimit(2)
                if let duration {
                    NowPlayingScrubber(
                        duration: max(duration, 0.1), isPlaying: player.isPlaying(itemID),
                        elapsed: { player.currentItemID == itemID ? player.elapsed() : 0 },
                        seek: { if player.currentItemID == itemID { player.seek(to: $0) } },
                        id: "audio-scrubber"
                    )
                    .frame(maxWidth: 360)
                }
                Button {
                    if let url { player.toggle(itemID: itemID, url: url, owner: owner, onFailure: onFailure) }
                } label: {
                    Image(systemName: player.isPlaying(itemID) ? "pause.fill" : "play.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .frame(width: 64, height: 64)
                        .background(.quaternary, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(url == nil)
                .accessibilityLabel(player.isPlaying(itemID) ? "Pausar" : "Tocar")
                .accessibilityIdentifier("audio-detail-toggle")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 110)
            .task(id: url) { await load() }
        }
    }

    private func load() async {
        guard let url else {
            isMissing = true
            return
        }
        let state = await AudioDurationCache.shared.state(for: url)
        guard !Task.isCancelled else { return }
        switch state {
        case .missing:
            isMissing = true
            duration = nil
        case .ready(let seconds):
            isMissing = false
            duration = seconds
        }
    }
}
