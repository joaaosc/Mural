import CoreGraphics
import Foundation
import MuralKit
import MusicKit

/// A busca no catálogo do Apple Music (músicas, álbuns e playlists) e a permissão de acesso, pelo MusicKit. O tocador do Mural
/// (`MusicKitService`) e o Editor do Mural usam esta mesma busca.
public enum MusicCatalogSearch {
    /// Quantos itens de cada tipo a busca pede.
    public static let limit = 10

    /// Procura o termo no catálogo, na ordem músicas, álbuns e playlists.
    public static func search(term: String) async throws -> [MusicSnapshot] {
        var request = MusicCatalogSearchRequest(term: term, types: [Song.self, Album.self, Playlist.self])
        request.limit = limit
        let response = try await request.response()
        return response.songs.map(snapshot(of:)) + response.albums.map(snapshot(of:)) + response.playlists.map(snapshot(of:))
    }

    /// A permissão de agora, como a folha de busca a mostra.
    public static var access: EditorMusicAccess {
        EditorMusicAccess(MusicAuthorization.currentStatus)
    }

    /// Pede a permissão (o sistema só pergunta uma vez) e devolve a de depois.
    public static func requestAccess() async -> EditorMusicAccess {
        _ = await MusicAuthorization.request()
        return access
    }

    /// `#rrggbb` em sRGB; `nil` sem cor ou sem como converter.
    public nonisolated static func hex(_ color: CGColor?) -> String? {
        guard let color, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let converted = color.converted(to: space, intent: .defaultIntent, options: nil),
            let components = converted.components, components.count >= 3
        else { return nil }
        let bytes = components.prefix(3).map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", bytes[0], bytes[1], bytes[2])
    }

    // MARK: Interno

    private static func snapshot(of song: Song) -> MusicSnapshot {
        MusicSnapshot(
            kind: .song, catalogID: song.id.rawValue, url: song.url, title: song.title, subtitle: song.artistName,
            albumTitle: song.albumTitle, backgroundHex: hex(song.artwork?.backgroundColor),
            primaryTextHex: hex(song.artwork?.primaryTextColor), secondaryTextHex: hex(song.artwork?.secondaryTextColor),
            duration: song.duration)
    }

    private static func snapshot(of album: Album) -> MusicSnapshot {
        MusicSnapshot(
            kind: .album, catalogID: album.id.rawValue, url: album.url, title: album.title, subtitle: album.artistName,
            backgroundHex: hex(album.artwork?.backgroundColor), primaryTextHex: hex(album.artwork?.primaryTextColor),
            secondaryTextHex: hex(album.artwork?.secondaryTextColor), trackCount: album.trackCount)
    }

    private static func snapshot(of playlist: Playlist) -> MusicSnapshot {
        MusicSnapshot(
            kind: .playlist, catalogID: playlist.id.rawValue, url: playlist.url, title: playlist.name, subtitle: playlist.curatorName,
            backgroundHex: hex(playlist.artwork?.backgroundColor), primaryTextHex: hex(playlist.artwork?.primaryTextColor),
            secondaryTextHex: hex(playlist.artwork?.secondaryTextColor))
    }
}

extension EditorMusicAccess {
    /// A permissão do MusicKit, com o caso desconhecido tratado como recusa.
    public init(_ status: MusicAuthorization.Status) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .restricted: self = .restricted
        case .authorized: self = .granted
        @unknown default: self = .denied
        }
    }
}

/// "Música…" com o MusicKit direto, para o app que não tem tocador próprio (o Editor do Mural).
public final class MusicKitCatalog: EditorMusicCatalog {
    public init() {}

    public var access: EditorMusicAccess { MusicCatalogSearch.access }

    public func requestAccess() async -> EditorMusicAccess {
        await MusicCatalogSearch.requestAccess()
    }

    public func search(term: String) async throws -> [MusicSnapshot] {
        try await MusicCatalogSearch.search(term: term)
    }
}
