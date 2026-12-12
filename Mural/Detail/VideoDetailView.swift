import AVKit
import Combine
import SwiftUI

/// Vídeo com os controles padrão do sistema. Ao sair da tela o player é liberado (o decodificador e os quadros em memória vão
/// junto); a volta à página monta outro, porque a `.task` recomeça ao reaparecer.
struct VideoDetailView: View {
    let url: URL?
    let title: String
    /// Título dado pela pessoa (como na página da foto); `nil` quando o título é o automático do arquivo.
    var shownTitle: String? = nil

    @State private var player: AVPlayer?
    /// O arquivo existe, mas o sistema não conseguiu preparar o vídeo (corrompido ou formato sem suporte).
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            if let shownTitle {
                Text(shownTitle)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 110)
                    .padding(.top, 40)
                    .accessibilityAddTraits(.isHeader)
            }
            content
        }
    }

    private var content: some View {
        Group {
            if url == nil {
                ContentUnavailableView("Vídeo não encontrado", systemImage: "exclamationmark.triangle")
            } else if failed {
                ContentUnavailableView(
                    "Não foi possível abrir o vídeo", systemImage: "exclamationmark.triangle",
                    description: Text("O arquivo pode estar danificado ou estar num formato que o Mac não reproduz."))
            } else if let player {
                PlayerView(player: player)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Vídeo \(title)")
            } else {
                ProgressView()
            }
        }
        .clipShape(.rect(cornerRadius: Theme.mediaCorner))
        .padding(.horizontal, 110)
        .padding(.top, shownTitle == nil ? 70 : 16)
        .padding(.bottom, 80)
        .accessibilityLabel("Vídeo \(title)")
        .task(id: url) {
            releasePlayer()
            guard let url else { return }
            failed = false
            let item = AVPlayerItem(asset: AVURLAsset.local(url))
            let nextPlayer = AVPlayer(playerItem: item)
            player = nextPlayer
            // Espera o sistema decidir: pronto ou falho. A tarefa acaba quando a vista sai ou o endereço muda.
            await withTaskCancellationHandler {
                for await status in item.publisher(for: \.status).values where status != .unknown {
                    failed = status == .failed
                    break
                }
            } onCancel: {
                Task { @MainActor in
                    guard player === nextPlayer else { return }
                    releasePlayer()
                }
            }
        }
    }

    private func releasePlayer() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }
}
