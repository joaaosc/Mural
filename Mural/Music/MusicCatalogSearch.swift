import CoreGraphics
import Foundation
import MuralEditorKit
import MuralKit
import MusicKit
import OSLog

/// A busca no catálogo do Apple Music (músicas, álbuns e playlists) e a permissão de acesso, exclusiva do app principal Buvard.
/// Os resultados devolvem `MusicSnapshot` enxuto (sem metadados/cores do catálogo) e aquecem `MusicLiveSessionStore` apenas em RAM.
enum MusicCatalogSearch {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.joaocosta.Mural", category: "MusicCatalogSearch")

    /// Quantos itens de cada tipo a busca pede.
    static let limit = 10

    /// Procura o termo no catálogo, na ordem músicas, álbuns e playlists.
    static func search(term: String) async throws -> [MusicSnapshot] {
        do {
            let response = try await withSongFallback { songsOnly in
                var request = MusicCatalogSearchRequest(
                    term: term, types: songsOnly ? [Song.self] : [Song.self, Album.self, Playlist.self])
                request.limit = limit
                return try await request.response()
            }
            let live = MusicLiveSessionStore.shared
            var results: [MusicSnapshot] = []
            results.reserveCapacity(response.songs.count + response.albums.count + response.playlists.count)
            for song in response.songs {
                let snap = snapshot(of: song)
                live.record(song: song, key: snap.dedupeKey)
                results.append(snap)
            }
            for album in response.albums {
                let snap = snapshot(of: album)
                live.record(album: album, key: snap.dedupeKey)
                results.append(snap)
            }
            for playlist in response.playlists {
                let snap = snapshot(of: playlist)
                live.record(playlist: playlist, key: snap.dedupeKey)
                results.append(snap)
            }
            return results
        } catch {
            try Task.checkCancellation()
            if let urlError = error as? URLError, urlError.code == .cancelled { throw error }
            if error is CancellationError { throw error }
            if let tokenError = error as? MusicTokenRequestError {
                logger.error("Falha de token na busca musical: \(tokenError.rawValue, privacy: .public)")
                if let failure = tokenFailure(tokenError) { throw failure }
                throw error
            }
            if let dataError = error as? MusicDataRequest.Error {
                logger.error(
                    "Falha da busca musical: HTTP \(dataError.status, privacy: .public), código \(dataError.code, privacy: .public)")
                if dataError.status == 401 { throw EditorMusicSearchError.appAuthorizationFailed }
            } else {
                let nsError = error as NSError
                logger.error("Falha da busca musical: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)")
            }
            if error is URLError { throw error }
            if isRegionUnavailable(error) { throw EditorMusicSearchError.regionUnavailable }
            if await !isStorefrontAvailable() { throw EditorMusicSearchError.regionUnavailable }
            throw error
        }
    }

    // Se um álbum ou uma playlist não decodificar, ainda é possível recuperar as faixas.
    static func withSongFallback<Result>(_ request: (_ songsOnly: Bool) async throws -> Result) async throws -> Result {
        do {
            return try await request(false)
        } catch is DecodingError {
            try Task.checkCancellation()
            return try await request(true)
        }
    }

    nonisolated static func tokenFailure(_ error: MusicTokenRequestError) -> EditorMusicSearchError? {
        switch error {
        case .developerTokenRequestFailed: .appAuthorizationFailed
        case .userNotSignedIn: .accountSignInRequired
        case .privacyAcknowledgementRequired: .accountPrivacyAcknowledgementRequired
        default: nil
        }
    }

    /// Classifica se um erro do MusicKit indica ausência ou rejeição da loja (`storefront`) da conta. Erros de autenticação (403)
    /// ou restrição de um único item (451) ficam de fora para não culpar o serviço inteiro pela região.
    nonisolated static func isRegionUnavailable(_ error: any Error) -> Bool {
        if let searchError = error as? EditorMusicSearchError { return searchError == .regionUnavailable }
        if let dataError = error as? MusicDataRequest.Error {
            return isStorefrontUnavailable(status: dataError.status, storefrontParameter: dataError.source == .parameter("storefront"))
        }
        return false
    }

    /// Regra pura para erro explícito de loja inválida/indisponível na Apple Music API: apenas parâmetro `storefront` com HTTP
    /// 400 ou 404. HTTP 403 pode indicar autenticação/privacidade e HTTP 451 pode restringir um único item.
    nonisolated static func isStorefrontUnavailable(status: Int, storefrontParameter: Bool) -> Bool {
        storefrontParameter && (status == 400 || status == 404)
    }

    /// Confere se o código de país devolvido pelo MusicKit representa uma loja válida.
    nonisolated static func isStorefrontAvailable(countryCode: String?) -> Bool {
        guard let countryCode else { return false }
        return !countryCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Consulta se a conta atual tem uma loja do Apple Music disponível. Só devolve `false` quando o serviço confirma ausência de
    /// loja ou rejeita a região; falha de rede ou falta de permissão devolve `true` para não atribuir à região sem prova.
    static func isStorefrontAvailable() async -> Bool {
        do {
            let code = try await MusicDataRequest.currentCountryCode
            return isStorefrontAvailable(countryCode: code)
        } catch {
            return !isRegionUnavailable(error)
        }
    }

    /// `#rrggbb` em sRGB; `nil` sem cor ou sem como converter. Usado apenas para cores em RAM (`MusicLiveMetadata`).
    nonisolated static func hex(_ color: CGColor?) -> String? {
        guard let color, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let converted = color.converted(to: space, intent: .defaultIntent, options: nil),
            let components = converted.components, components.count >= 3
        else { return nil }
        let bytes = components.prefix(3).map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", bytes[0], bytes[1], bytes[2])
    }

    // MARK: Snapshots enxutos (zero metadados de catálogo persistidos)

    private static func snapshot(of song: Song) -> MusicSnapshot {
        MusicSnapshot(kind: .song, catalogID: song.id.rawValue, url: song.url, title: song.title)
    }

    private static func snapshot(of album: Album) -> MusicSnapshot {
        MusicSnapshot(kind: .album, catalogID: album.id.rawValue, url: album.url, title: album.title)
    }

    private static func snapshot(of playlist: Playlist) -> MusicSnapshot {
        MusicSnapshot(kind: .playlist, catalogID: playlist.id.rawValue, url: playlist.url, title: playlist.name)
    }
}
