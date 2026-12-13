import CoreGraphics
import Foundation
import MuralKit
import MusicKit
import OSLog

/// A busca no catálogo do Apple Music (músicas, álbuns e playlists) e a permissão de acesso, pelo MusicKit. O tocador do Buvard
/// (`MusicKitService`) e o Editor do Buvard usam esta mesma busca.
public enum MusicCatalogSearch {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "MuralEditorKit", category: "MusicCatalogSearch")

    /// Quantos itens de cada tipo a busca pede.
    public static let limit = 10

    /// Procura o termo no catálogo, na ordem músicas, álbuns e playlists.
    public static func search(term: String) async throws -> [MusicSnapshot] {
        do {
            let response = try await withSongFallback { songsOnly in
                var request = MusicCatalogSearchRequest(
                    term: term, types: songsOnly ? [Song.self] : [Song.self, Album.self, Playlist.self])
                request.limit = limit
                return try await request.response()
            }
            return response.songs.map(snapshot(of:)) + response.albums.map(snapshot(of:)) + response.playlists.map(snapshot(of:))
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
    public nonisolated static func isRegionUnavailable(_ error: any Error) -> Bool {
        if let searchError = error as? EditorMusicSearchError { return searchError == .regionUnavailable }
        if let dataError = error as? MusicDataRequest.Error {
            return isStorefrontUnavailable(status: dataError.status, storefrontParameter: dataError.source == .parameter("storefront"))
        }
        return false
    }

    /// Regra pura para erro explícito de loja inválida/indisponível na Apple Music API: apenas parâmetro `storefront` com HTTP
    /// 400 ou 404. HTTP 403 pode indicar autenticação/privacidade e HTTP 451 pode restringir um único item.
    public nonisolated static func isStorefrontUnavailable(status: Int, storefrontParameter: Bool) -> Bool {
        storefrontParameter && (status == 400 || status == 404)
    }

    /// Confere se o código de país devolvido pelo MusicKit representa uma loja válida.
    public nonisolated static func isStorefrontAvailable(countryCode: String?) -> Bool {
        guard let countryCode else { return false }
        return !countryCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Consulta se a conta atual tem uma loja do Apple Music disponível. Só devolve `false` quando o serviço confirma ausência de
    /// loja ou rejeita a região; falha de rede ou falta de permissão devolve `true` para não atribuir à região sem prova.
    public static func isStorefrontAvailable() async -> Bool {
        do {
            let code = try await MusicDataRequest.currentCountryCode
            return isStorefrontAvailable(countryCode: code)
        } catch {
            return !isRegionUnavailable(error)
        }
    }

    /// Consulta o catálogo pelo tipo e pelo id do cartão e devolve o que ele sabe (artista, álbum, duração, data), mantendo o
    /// endereço e a loja do cartão. `nil` sem id ou para estação (não há conversor) e quando o catálogo não acha o item.
    public static func lookup(_ source: MusicSnapshot) async throws -> MusicSnapshot? {
        guard let catalogID = source.catalogID else { return nil }
        let id = MusicItemID(catalogID)
        var found: MusicSnapshot?
        switch source.kind {
        case .song:
            var request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: id)
            request.options = [.findEquivalents]
            found = try await request.response().items.first.map(snapshot(of:))
        case .album:
            var request = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: id)
            request.options = [.findEquivalents]
            found = try await request.response().items.first.map(snapshot(of:))
        case .playlist:
            // A API da Apple documenta equivalência de catálogo para álbuns, músicas e videoclipes; playlists vão na consulta direta.
            found = try await MusicCatalogResourceRequest<Playlist>(matching: \.id, equalTo: id).response().items.first
                .map(snapshot(of:))
        case .station:
            return nil
        }
        guard var found else { return nil }
        found.url = source.url ?? found.url
        found.storefront = source.storefront
        return found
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

    /// `AAAA-MM-DD` em UTC, o formato guardado no cartão.
    private static func isoDay(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }

    private static func snapshot(of song: Song) -> MusicSnapshot {
        MusicSnapshot(
            kind: .song, catalogID: song.id.rawValue, url: song.url, title: song.title, subtitle: song.artistName,
            albumTitle: song.albumTitle, backgroundHex: hex(song.artwork?.backgroundColor),
            primaryTextHex: hex(song.artwork?.primaryTextColor), secondaryTextHex: hex(song.artwork?.secondaryTextColor),
            releaseDate: song.releaseDate.map(isoDay), duration: song.duration)
    }

    private static func snapshot(of album: Album) -> MusicSnapshot {
        MusicSnapshot(
            kind: .album, catalogID: album.id.rawValue, url: album.url, title: album.title, subtitle: album.artistName,
            backgroundHex: hex(album.artwork?.backgroundColor), primaryTextHex: hex(album.artwork?.primaryTextColor),
            secondaryTextHex: hex(album.artwork?.secondaryTextColor), trackCount: album.trackCount,
            releaseDate: album.releaseDate.map(isoDay))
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

/// "Música…" com o MusicKit direto, para o app que não tem tocador próprio (o Editor do Buvard).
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
