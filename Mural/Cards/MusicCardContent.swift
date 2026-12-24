import MuralKit
import SwiftUI

/// O desenho de um cartão de música: a capa quadrada no topo e, abaixo, o tipo, o título e (apenas ao vivo via MusicKit em RAM)
/// o artista e as cores da capa. Campos legados persistidos em `MusicSnapshot` são integralmente ignorados.
struct MusicCardContent: View {
    let music: MusicSnapshot
    let title: String
    var seedID: UUID? = nil
    var colorTag: TagColor? = nil

    @Environment(\.showsMusicArtwork) private var showsArtwork
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed

    var body: some View {
        let liveBox = MusicLiveSessionStore.shared.box(for: music.dedupeKey)
        let live = (showsArtwork && remoteContentAllowed) ? liveBox.metadata : nil
        let primary = live?.primaryTextColor ?? .primary
        let secondary = live?.secondaryTextColor ?? Theme.cardMetadata
        let paper = live?.paperColor

        VStack(alignment: .leading, spacing: 0) {
            // A capa ocupa a largura toda e o que sobra acima do texto: no mural, quase um quadrado.
            MusicArtwork(music: music, seedID: seedID, colorTag: colorTag)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Image(systemName: music.kind.symbol)
                        .font(CardType.caption)
                    Text(live?.detailLine(for: music.kind) ?? music.kind.displayName)
                        .font(CardType.caption.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(secondary)
                Text(title)
                    .font(CardType.title)
                    .foregroundStyle(primary)
                    .lineLimit(2)
                if let subtitle = live?.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(CardType.caption)
                        .foregroundStyle(secondary)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(Theme.cardShape)
        // A sombra é só do papel, como no cartão de link.
        .background {
            Group {
                if let paper { Theme.cardShape.fill(paper) } else { ThemeFill(\.paper, in: Theme.cardShape) }
            }
            .cardShadow()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        ([music.kind.displayName, title]).joined(separator: ", ")
    }
}
