import MuralKit
import SwiftUI

/// Página de um item do Apple Music: capa grande, título, artista, botões de tocar e, em álbum ou playlist, as faixas.
struct MusicDetailView: View {
    let item: BoardItem
    let session: BoardWindowSession?

    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @State private var trackList = MusicTrackList()
    @State private var accessTask: Task<Void, Never>?

    private struct LoadKey: Equatable {
        let itemID: UUID
        let remoteContentAllowed: Bool
    }

    var body: some View {
        // O item vem de fora e muda quando o tocador resolve o cartão; a página relê sempre.
        MusicDetailContent(
            item: item,
            state: trackList.state,
            phase: session?.musicPhase(of: item.id) ?? .idle,
            canPlay: session != nil,
            allowsPlayback: remoteContentAllowed || session?.musicPhase(of: item.id) == .playing,
            onToggle: { Task { await session?.toggleMusic(item.id) } },
            onOpenInMusic: { session?.openMusicInApp(item.id) },
            onPlayTrack: { id in Task { await session?.playMusic(item.id, startingAt: id) } },
            onAllowAccess: {
                guard let session, let music = item.music, remoteContentAllowed else { return }
                accessTask?.cancel()
                accessTask = Task {
                    await trackList.allowAccess(music, playback: session.musicPlayback) {
                        session.allowsRemoteMusicContent()
                    }
                    if session.allowsRemoteMusicContent() {
                        MusicLiveSessionStore.shared.request(music, remoteContentAllowed: true)
                    }
                }
            }
        )
        .onDisappear { accessTask?.cancel() }
        .task(id: LoadKey(itemID: item.id, remoteContentAllowed: remoteContentAllowed)) {
            accessTask?.cancel()
            guard let session, let music = item.music else { return }
            MusicLiveSessionStore.shared.request(music, remoteContentAllowed: remoteContentAllowed)
            await trackList.load(music, playback: session.musicPlayback, remoteContentAllowed: remoteContentAllowed)
        }
    }
}

/// Desenho da página com o estado injetado, para as prévias.
struct MusicDetailContent: View {
    let item: BoardItem
    let state: MusicTrackList.State
    let phase: MusicCardPhase
    let canPlay: Bool
    var allowsPlayback: Bool = true
    var onToggle: () -> Void = {}
    var onOpenInMusic: () -> Void = {}
    var onPlayTrack: (String) -> Void = { _ in }
    var onAllowAccess: () -> Void = {}

    @State private var isNarrow = false
    @Environment(\.readingLayout) private var layout
    @Environment(\.locale) private var locale
    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.showsMusicArtwork) private var showsArtwork

    private var liveMetadata: MusicLiveMetadata? {
        guard showsArtwork, remoteContentAllowed, let music = item.music else { return nil }
        return MusicLiveSessionStore.shared.box(for: music.dedupeKey).metadata
    }

    static func badgeName(for locale: Locale) -> String {
        switch locale.language.languageCode?.identifier {
        case "pt": "ListenOnAppleMusic"
        case "de": "ListenOnAppleMusic-de"
        case "es": "ListenOnAppleMusic-es"
        case "fr": "ListenOnAppleMusic-fr"
        default: "ListenOnAppleMusic-en"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                header
                tracks
            }
            .frame(maxWidth: .infinity, alignment: isNarrow ? .center : .leading)
            .padding(.top, 100)
            .padding(.bottom, 110)
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: Bool.self) {
            $0.size.width < 640
        } action: {
            isNarrow = $0
        }
        .background { (liveMetadata?.paperColor?.opacity(0.18) ?? .clear).ignoresSafeArea() }
        .discreetScrollIndicators()
    }

    // MARK: Cabeçalho

    private var header: some View {
        // Mesmas duas views nos dois layouts: a capa e o texto mudam de lugar sem serem recriados.
        let layout =
            isNarrow
            ? AnyLayout(VStackLayout(alignment: .center, spacing: 20))
            : AnyLayout(HStackLayout(alignment: .bottom, spacing: 28))
        return layout {
            artworkView
            info(alignment: isNarrow ? .center : .leading)
        }
        .frame(maxWidth: .infinity, alignment: isNarrow ? .center : .leading)
    }

    @ViewBuilder
    private var artworkView: some View {
        if let music = item.music {
            MusicArtwork(music: music, seedID: item.id, colorTag: item.colorTag, symbolSize: 56)
                .frame(width: layout.musicArtworkSide, height: layout.musicArtworkSide)
                .clipShape(.rect(cornerRadius: Theme.cardCorner))
                .cardShadow()
        }
    }

    private func info(alignment: HorizontalAlignment) -> some View {
        let live = liveMetadata
        return VStack(alignment: alignment, spacing: 8) {
            if let music = item.music {
                let detail = live?.detailLine(for: music.kind) ?? music.kind.displayName
                Text([detail, live?.releaseYear].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Text(item.title)
                .font(.pageTitle)
                .accessibilityAddTraits(.isHeader)
                .textSelection(.enabled)
            if let subtitle = live?.subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.title3).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if canPlay { buttons.padding(.top, 8) }
        }
        .multilineTextAlignment(alignment == .center ? .center : .leading)
    }

    private var buttons: some View {
        HStack(spacing: 10) {
            Button(action: onToggle) {
                HStack(spacing: 6) {
                    if phase == .loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: phase == .playing ? "pause.fill" : "play.fill")
                    }
                    Text(phase == .playing ? "Pausar" : "Tocar")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!allowsPlayback)
            if let music = item.music, MusicOpener.showsListenBadge(for: music) {
                Button(action: onOpenInMusic) {
                    Image(Self.badgeName(for: locale)).renderingMode(.original).resizable().scaledToFit().frame(height: 40)
                }
                .buttonStyle(MusicBadgeButtonStyle())
                .padding(4)  // margem livre de 1/10 da altura que o guia pede
                .accessibilityLabel("Ouça no Apple Music")
            } else {
                Button("Abrir no Música", action: onOpenInMusic)
            }
        }
    }

    // MARK: Faixas

    @ViewBuilder
    private var tracks: some View {
        switch state {
        case .idle, .hidden:
            EmptyView()
        case .loading:
            ProgressView().frame(maxWidth: layout.musicTracksWidth)
        case .loaded(let rows):
            LazyVStack(spacing: 0) {
                ForEach(rows) { row in
                    VStack(spacing: 0) {
                        if row.id != rows.first?.id { Divider() }
                        MusicTrackRowView(row: row, itemSubtitle: liveMetadata?.subtitle, canPlay: canPlay) { onPlayTrack(row.id) }
                    }
                }
            }
            .frame(maxWidth: layout.musicTracksWidth)
        case .needsAccess:
            VStack(alignment: .leading, spacing: 12) {
                Text("Para ver as faixas, o Buvard precisa do acesso ao Apple Music.").foregroundStyle(.secondary)
                Button("Permitir acesso", action: onAllowAccess)
            }
            .frame(maxWidth: layout.musicTracksWidth, alignment: .leading)
        case .denied:
            VStack(alignment: .leading, spacing: 12) {
                Text(
                    "O acesso ao Apple Music está desligado em Ajustes do Sistema › Privacidade e Segurança › Mídia e Apple Music.",
                    comment: "Caminho de menu do macOS na frase: use os nomes oficiais do macOS no seu idioma"
                )
                .foregroundStyle(.secondary)
                Button("Abrir Ajustes do Sistema") { SystemSettingsPane.media.open() }
            }
            .frame(maxWidth: layout.musicTracksWidth, alignment: .leading)
        case .restricted:
            Text(RestrictedAccessText.message(for: "Apple Music"))
                .foregroundStyle(.secondary)
                .frame(maxWidth: layout.musicTracksWidth, alignment: .leading)
        case .blocked:
            Text("Permita carregar conteúdo da web")
                .foregroundStyle(.secondary)
                .frame(maxWidth: layout.musicTracksWidth, alignment: .leading)
        case .regionUnavailable:
            Text(MusicPlayback.regionUnavailableMessage)
                .foregroundStyle(.secondary)
                .frame(maxWidth: layout.musicTracksWidth, alignment: .leading)
        case .unavailable:
            Text("As faixas não puderam ser carregadas.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: layout.musicTracksWidth, alignment: .leading)
        }
    }
}

/// Uma faixa da lista: toca a partir dela ao clicar.
private struct MusicTrackRowView: View {
    let row: MusicTrackRow
    let itemSubtitle: String?
    let canPlay: Bool
    let onPlay: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: onPlay) {
            HStack(spacing: 12) {
                Text("\(row.number)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 24, alignment: .trailing)
                Text(row.title).lineLimit(1)
                if let artist = row.artist, !artist.isEmpty, artist != itemSubtitle {
                    Text(artist).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                if let duration = row.duration {
                    Text(MusicSnapshot.clock(duration)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovering && canPlay ? Color.primary.opacity(0.07) : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!canPlay)
        .onHover { isHovering = $0 }
        .accessibilityLabel("Tocar \(row.title)")
    }
}

#if DEBUG
#Preview("Álbum, claro") {
    MusicDetailContent(item: MusicPreviewData.item, state: .loaded(MusicPreviewData.rows), phase: .idle, canPlay: true)
        .frame(width: 900, height: 700)
        .preferredColorScheme(.light)
}

#Preview("Álbum, escuro, tocando") {
    MusicDetailContent(item: MusicPreviewData.item, state: .loaded(MusicPreviewData.rows), phase: .playing, canPlay: true)
        .frame(width: 900, height: 700)
        .preferredColorScheme(.dark)
}

#Preview("Janela estreita") {
    MusicDetailContent(item: MusicPreviewData.item, state: .needsAccess, phase: .idle, canPlay: true)
        .frame(width: 520, height: 700)
}

private enum MusicPreviewData {
    static let item = BoardItem(
        kind: .music, title: "Abbey Road",
        music: MusicSnapshot(
            kind: .album, title: "Abbey Road", subtitle: "The Beatles", backgroundHex: "#1f3a5f", trackCount: 17,
            releaseDate: "1969-09-26"))
    static let rows = [
        MusicTrackRow(id: "1", number: 1, title: "Come Together", artist: "The Beatles", duration: 259),
        MusicTrackRow(id: "2", number: 2, title: "Something", artist: "The Beatles", duration: 183),
        MusicTrackRow(id: "3", number: 3, title: "Here Comes the Sun", artist: "George Harrison", duration: 185),
    ]
}
#endif

/// Devolve o rótulo sem mudança: `.plain` escurece o selo durante o clique, e o guia de identidade da Apple não permite
/// alterar o desenho. O foco pelo teclado e a ação seguem os do botão.
private struct MusicBadgeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
