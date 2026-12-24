import MuralKit
import MusicKit
import SwiftUI

/// Capa de um item do Apple Music: quando permitido e carregado em RAM pelo MusicKit, usa `ArtworkImage` oficial;
/// offline, bloqueado, em capas de mural ou no PNG exportado, usa `MusicEditorialCover` em vetor puro.
struct MusicArtwork: View {
    let music: MusicSnapshot
    var seedID: UUID? = nil
    var colorTag: TagColor? = nil
    var symbolSize: CGFloat = 30

    @Environment(\.showsMusicArtwork) private var showsArtwork
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed

    var body: some View {
        let liveBox = MusicLiveSessionStore.shared.box(for: music.dedupeKey)
        Color.clear
            .overlay {
                if showsArtwork, remoteContentAllowed, let artwork = liveBox.metadata?.artwork {
                    GeometryReader { proxy in
                        ArtworkImage(artwork, width: max(proxy.size.width, 1), height: max(proxy.size.height, 1))
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                } else {
                    MusicEditorialCover(
                        kind: music.kind,
                        tone: MusicEditorialPalette.tone(for: colorTag, seedID: seedID, fallbackKey: music.dedupeKey),
                        symbolSize: symbolSize)
                }
            }
            .clipped()
    }
}

/// Cartão de música em miniatura: a capa quadrada no topo e, abaixo, o tipo, o título e (quando ao vivo) o artista.
struct MusicCard: View {
    let item: BoardItem

    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.showsMusicArtwork) private var showsMusicArtwork

    var body: some View {
        if let music = item.music {
            MusicCardContent(music: music, title: item.title, seedID: item.id, colorTag: item.colorTag)
                .task(id: LiveTrigger(key: music.dedupeKey, isAllowed: remoteContentAllowed && showsMusicArtwork)) {
                    MusicLiveSessionStore.shared.request(music, remoteContentAllowed: remoteContentAllowed && showsMusicArtwork)
                }
        } else {
            CardTitleFallback(title: item.title)
        }
    }

    private struct LiveTrigger: Equatable {
        let key: String
        let isAllowed: Bool
    }
}

#if DEBUG
/// Amostras editoriais offline, no claro e no escuro.
private struct MusicCardSamples: View {
    var body: some View {
        HStack(spacing: 16) {
            sample(MusicSnapshot(kind: .album, title: "Abbey Road"), color: .blue)
            sample(MusicSnapshot(kind: .song, title: "Something"), color: .green)
            sample(MusicSnapshot(kind: .playlist, title: "Para ouvir de manhã"), color: nil)
        }
    }

    private func sample(_ music: MusicSnapshot, color: TagColor?) -> some View {
        MusicCard(item: BoardItem(kind: .music, title: music.title, music: music, colorTag: color))
            .frame(width: 150, height: 210)
    }
}

#Preview("Claro", traits: .fixedLayout(width: 540, height: 260)) {
    MusicCardSamples().padding(20).background(Theme.canvas)
}

#Preview("Escuro", traits: .fixedLayout(width: 540, height: 260)) {
    MusicCardSamples().padding(20).background(Theme.canvas).preferredColorScheme(.dark)
}
#endif

extension EnvironmentValues {
    /// Falso na capa do mural e na imagem PNG exportada: a capa e os metadados do Apple Music só aparecem ao vivo dentro do app.
    @Entry var showsMusicArtwork = true
}
