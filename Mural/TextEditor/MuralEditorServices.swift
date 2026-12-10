import MuralEditorKit
import MuralKit
import SwiftUI

/// Os serviços do Buvard para o editor de texto do pacote: a tira do cartão embutido da página de leitura (`EmbeddedCardStrip`, com
/// as cores e medidas do tema), a busca do Apple Music do tocador (`MusicCenter`) e a folha de lembretes (`RemindersCenter`).
/// Uma só para o app inteiro, posta no ambiente da janela do editor.
final class MuralEditorServices: EditorServices {
    static let shared = MuralEditorServices()

    private let music: MuralMusicCatalog

    init(music: any MusicProviding = MusicCenter.shared) {
        self.music = MuralMusicCatalog(provider: music)
    }

    var appName: String { "Buvard" }

    func cardStrip(for card: EmbeddedCard, title: String) -> AnyView {
        AnyView(EmbeddedCardStrip(card: card, title: title))
    }

    func cardLabel(for card: EmbeddedCard, title: String) -> String {
        EmbeddedCardWording.label(for: card, title: title)
    }

    var cardCornerRadius: CGFloat { Theme.cardCorner }

    var musicCatalog: (any EditorMusicCatalog)? { music }

    func musicSearchRow(for music: MusicSnapshot) -> AnyView {
        AnyView(MuralMusicSearchRow(music: music))
    }

    var offersReminders: Bool { true }

    func reminderPicker(onPick: @escaping ([ReminderSnapshot]) -> Void) -> AnyView {
        AnyView(ReminderPickerSheet(provider: RemindersCenter.shared, onPick: onPick))
    }
}

/// A busca de "Música…" pelo tocador do Buvard: a mesma permissão e o mesmo catálogo do resto do app.
final class MuralMusicCatalog: EditorMusicCatalog {
    let provider: any MusicProviding

    init(provider: any MusicProviding) {
        self.provider = provider
    }

    var access: EditorMusicAccess { EditorMusicAccess(provider.access) }

    func requestAccess() async -> EditorMusicAccess {
        EditorMusicAccess(await provider.requestAccess())
    }

    func search(term: String) async throws -> [MusicSnapshot] {
        do {
            return try await provider.search(term: term)
        } catch MusicPlaybackError.regionUnavailable {
            throw EditorMusicSearchError.regionUnavailable
        }
    }
}

extension EditorMusicAccess {
    init(_ access: MusicAccess) {
        switch access {
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .granted: self = .granted
        }
    }
}

/// Uma linha dos resultados da busca de música no Mural: a capa (ou o símbolo do tipo na cor dela), o título e o artista com o tipo.
private struct MuralMusicSearchRow: View {
    let music: MusicSnapshot

    var body: some View {
        HStack(spacing: 10) {
            MusicArtwork(music: music, maxPixelSize: 96)
                .frame(width: 32, height: 32)
                .clipShape(.rect(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 1) {
                Text(music.title).lineLimit(1)
                Text([music.subtitle, music.detailLine].compactMap(\.self).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
