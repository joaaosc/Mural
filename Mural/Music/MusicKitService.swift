import Combine
import CoreGraphics
import Foundation
import MuralEditorKit
import MuralKit
import MusicKit
import Observation

/// Leva o `ApplicationMusicPlayer` (que o SDK não declara `Sendable`) através de um `await` sem erro de isolamento. É seguro porque
/// existe uma única instância e o app só a usa a partir do ator principal; o SDK exige este desvio, e este é o único lugar que o faz.
/// As chamadas assíncronas ficam aqui dentro, onde o tocador nunca muda de região de isolamento.
private nonisolated struct SendablePlayer: @unchecked Sendable {
    private let value: ApplicationMusicPlayer

    init(_ value: ApplicationMusicPlayer) {
        self.value = value
    }

    func play() async throws { try await value.play() }
    func skipToNextEntry() async throws { try await value.skipToNextEntry() }
    func skipToPreviousEntry() async throws { try await value.skipToPreviousEntry() }
}

/// Ponte real com o Apple Music, pelo MusicKit. O "Tocando agora" do sistema fica por conta do `ApplicationMusicPlayer`:
/// este serviço nunca escreve no `MPNowPlayingInfoCenter`.
@MainActor
@Observable
final class MusicKitService: MusicProviding {
    /// Item já resolvido, para não pedir de novo.
    private enum Resolved {
        case album(Album)
        case song(Song)
        case playlist(Playlist)
        case station(Station)
    }

    private(set) var status: MusicPlayerStatus = .stopped
    private(set) var nowPlaying: MusicNowPlaying?
    private(set) var shuffle: MusicShuffle?
    private(set) var repeatMode: MusicRepeat?
    /// Muda a cada `seek(to:)`: a posição não é observável, e com o tocador pausado nada mais redesenharia a tela.
    private(set) var seekGeneration = 0
    @ObservationIgnored var onPlaybackEnded: (@MainActor () -> Void)?
    /// Lido na hora: criar o serviço (cada mural aberto cria a sessão com ele) não acorda o tocador.
    private var player: ApplicationMusicPlayer { ApplicationMusicPlayer.shared }
    @ObservationIgnored private var resolved: [String: Resolved] = [:]
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored private var queueObservation: Task<Void, Never>?
    @ObservationIgnored private var playerStartGeneration = 0

    deinit {
        observation?.cancel()
        queueObservation?.cancel()
    }

    /// Posição na entrada atual. Enquanto o tocador não foi usado devolve 0, para não acordá-lo.
    var playbackTime: TimeInterval {
        _ = seekGeneration
        return observation == nil ? 0 : player.playbackTime
    }

    /// Passa a acompanhar o tocador só no primeiro uso: abrir um mural com música não acorda o Apple Music.
    private func observeIfNeeded() {
        guard observation == nil else { return }
        observation = Task { [weak self] in
            guard let player = self?.player else { return }
            for await _ in player.state.objectWillChange.values {
                // O aviso chega antes da mudança.
                await Task.yield()
                guard let self else { return }
                self.applyStatus(Self.map(player.state.playbackStatus))
                self.applyModes()
            }
        }
        observeQueue()
    }

    /// Acompanha a fila atual. Atribuir `player.queue` troca o objeto, então assina de novo a cada troca.
    private func observeQueue() {
        queueObservation?.cancel()
        queueObservation = Task { [weak self] in
            guard let queue = self?.player.queue else { return }
            for await _ in queue.objectWillChange.values {
                // O aviso chega antes da mudança.
                await Task.yield()
                guard let self else { return }
                self.refreshNowPlaying()
            }
        }
    }

    /// Copia aleatório e repetição do tocador; `nil` onde ele não os oferece.
    private func applyModes() {
        let state = player.state
        let newShuffle = state.shuffleMode.map { $0 == .off ? MusicShuffle.off : .songs }
        let newRepeat = state.repeatMode.map { mode -> MusicRepeat in
            switch mode {
            case .all: .all
            case .one: .one
            default: .none
            }
        }
        if shuffle != newShuffle { shuffle = newShuffle }
        if repeatMode != newRepeat { repeatMode = newRepeat }
    }

    /// Aplica o estado do tocador. Passar de tocando/pausado para parado é o fim da reprodução.
    private func applyStatus(_ new: MusicPlayerStatus) {
        let previous = status
        status = new
        if new == .stopped, previous != .stopped {
            nowPlaying = nil
            onPlaybackEnded?()
        } else {
            refreshNowPlaying()
        }
    }

    /// Relê a entrada atual da fila. Sem entrada com o tocador pausado, depois de já ter havido uma, a fila acabou.
    private func refreshNowPlaying() {
        guard let entry = player.queue.currentEntry else {
            if nowPlaying != nil, status == .paused {
                nowPlaying = nil
                onPlaybackEnded?()
            }
            return
        }
        let duration: TimeInterval?
        switch entry.item {
        case .song(let song): duration = song.duration
        case .musicVideo(let video): duration = video.duration
        default: duration = nil
        }
        let value = MusicNowPlaying(
            entryID: entry.id, title: entry.title, subtitle: entry.subtitle, duration: duration,
            artwork: entry.artwork)
        if nowPlaying != value { nowPlaying = value }
    }

    private static func map(_ status: MusicPlayer.PlaybackStatus) -> MusicPlayerStatus {
        switch status {
        case .playing: .playing
        case .paused, .interrupted: .paused
        default: .stopped
        }
    }

    // MARK: Acesso

    var access: MusicAccess {
        switch MusicAuthorization.currentStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        case .restricted: .restricted
        case .authorized: .granted
        @unknown default: .denied
        }
    }

    func requestAccess() async -> MusicAccess {
        _ = await MusicAuthorization.request()
        return access
    }

    func eligibility(isAllowed: @MainActor () -> Bool) async -> MusicPlaybackEligibility {
        do {
            let subscription = try await MusicSubscription.current
            guard !Task.isCancelled, isAllowed() else { return .cannotPlay }
            if subscription.canPlayCatalogContent { return .canPlay }
            if subscription.canBecomeSubscriber { return .canSubscribe }
            let storefrontAvailable = await MusicCatalogSearch.isStorefrontAvailable()
            return Self.eligibility(
                canPlayCatalogContent: false, canBecomeSubscriber: false, storefrontAvailable: storefrontAvailable)
        } catch {
            guard !Task.isCancelled, isAllowed() else { return .cannotPlay }
            if error is CancellationError || error is URLError || error is MusicTokenRequestError { return .cannotPlay }
            if let subError = error as? MusicSubscription.Error,
                subError == .permissionDenied || subError == .privacyAcknowledgementRequired
            {
                return .cannotPlay
            }
            if MusicCatalogSearch.isRegionUnavailable(error) { return .regionUnavailable }
            if await !MusicCatalogSearch.isStorefrontAvailable() { return .regionUnavailable }
            return .cannotPlay
        }
    }

    nonisolated static func eligibility(
        canPlayCatalogContent: Bool, canBecomeSubscriber: Bool, storefrontAvailable: Bool
    ) -> MusicPlaybackEligibility {
        if canPlayCatalogContent { return .canPlay }
        if canBecomeSubscriber { return .canSubscribe }
        return storefrontAvailable ? .cannotPlay : .regionUnavailable
    }

    nonisolated static func playbackError(for error: any Error) -> MusicPlaybackError {
        if let playbackError = error as? MusicPlaybackError { return playbackError }
        if MusicCatalogSearch.isRegionUnavailable(error) { return .regionUnavailable }
        return .failed
    }

    /// Converte erros do MusicKit para `MusicPlaybackError`, consultando a disponibilidade da loja apenas fora de cancelamento,
    /// rede e autenticação para preservar o diagnóstico regional tanto na resolução quanto na reprodução efetiva.
    private func mapPlaybackError(_ error: any Error) async -> MusicPlaybackError {
        let mapped = Self.playbackError(for: error)
        if mapped != .failed { return mapped }
        if error is CancellationError || error is URLError || error is MusicTokenRequestError { return .failed }
        if await !MusicCatalogSearch.isStorefrontAvailable() { return .regionUnavailable }
        return .failed
    }

    // MARK: Tocar

    func play(
        _ snapshot: MusicSnapshot, startingAt trackID: String?, isAllowed: @MainActor () -> Bool
    ) async throws -> MusicSnapshot {
        try checkPlaybackAllowed(isAllowed)
        var snapshot = snapshot
        let item: Resolved
        do {
            (item, snapshot) = try await resolve(snapshot, isAllowed: isAllowed)
        } catch {
            try checkPlaybackAllowed(isAllowed)
            throw await mapPlaybackError(error)
        }
        try checkPlaybackAllowed(isAllowed)
        let queue: ApplicationMusicPlayer.Queue
        do {
            switch item {
            case .album(let album):
                // As faixas só são pedidas para começar de uma delas.
                if let trackID, let full = try? await album.with([.tracks]),
                    let track = full.tracks?.first(where: { $0.id.rawValue == trackID })
                {
                    queue = ApplicationMusicPlayer.Queue(album: full, startingAt: track)
                } else {
                    queue = [album]
                }
            case .playlist(let playlist):
                if let trackID, let full = try? await playlist.with([.entries]),
                    let entry = full.entries?.first(where: { $0.id.rawValue == trackID })
                {
                    queue = ApplicationMusicPlayer.Queue(playlist: full, startingAt: entry)
                } else {
                    queue = [playlist]
                }
            case .song(let song): queue = [song]
            case .station(let station): queue = [station]
            }
            try checkPlaybackAllowed(isAllowed)
            observeIfNeeded()
            player.queue = queue
            observeQueue()
            try await startPlayer(isAllowed: isAllowed)
        } catch {
            try checkPlaybackAllowed(isAllowed)
            throw await mapPlaybackError(error)
        }
        return snapshot
    }

    func resume(isAllowed: @MainActor () -> Bool) async throws {
        try checkPlaybackAllowed(isAllowed)
        observeIfNeeded()
        try await startPlayer(isAllowed: isAllowed)
    }

    private func checkPlaybackAllowed(_ isAllowed: @MainActor () -> Bool) throws {
        guard !Task.isCancelled, isAllowed() else { throw CancellationError() }
    }

    private func startPlayer(isAllowed: @MainActor () -> Bool) async throws {
        try checkPlaybackAllowed(isAllowed)
        playerStartGeneration &+= 1
        let generation = playerStartGeneration
        defer {
            // Uma conclusão tardia só pode parar a própria reprodução.
            if generation == playerStartGeneration, Task.isCancelled || !isAllowed() { stop() }
        }
        try await SendablePlayer(player).play()
        try checkPlaybackAllowed(isAllowed)
        guard generation == playerStartGeneration else { return }
        refreshNowPlaying()
    }

    func pause() { player.pause() }

    /// Para na hora e limpa o estado aqui mesmo, para o aviso de fim não disparar por uma parada nossa.
    func stop() {
        status = .stopped
        nowPlaying = nil
        player.stop()
    }

    func skipToNext() async throws {
        observeIfNeeded()
        let player = SendablePlayer(self.player)
        do { try await player.skipToNextEntry() } catch { throw MusicPlaybackError.failed }
        refreshNowPlaying()
    }

    func skipToPrevious() async throws {
        observeIfNeeded()
        if player.playbackTime > 3 {
            player.restartCurrentEntry()
        } else {
            do { try await SendablePlayer(player).skipToPreviousEntry() } catch { throw MusicPlaybackError.failed }
        }
        seekGeneration += 1
        refreshNowPlaying()
    }

    func setShuffle(_ mode: MusicShuffle) {
        observeIfNeeded()
        player.state.shuffleMode = mode == .off ? .off : .songs
        applyModes()
    }

    func setRepeat(_ mode: MusicRepeat) {
        observeIfNeeded()
        switch mode {
        case .none: player.state.repeatMode = MusicPlayer.RepeatMode.none
        case .all: player.state.repeatMode = .all
        case .one: player.state.repeatMode = .one
        }
        applyModes()
    }

    func seek(to time: TimeInterval) {
        observeIfNeeded()
        var target = max(time, 0)
        if let duration = nowPlaying?.duration { target = min(target, duration) }
        player.playbackTime = target
        seekGeneration += 1
    }

    // MARK: Resolver

    private func resolve(
        _ snapshot: MusicSnapshot, isAllowed: @MainActor () -> Bool = { true }
    ) async throws -> (Resolved, MusicSnapshot) {
        if let cached = resolved[snapshot.dedupeKey] { return (cached, snapshot) }
        var snapshot = snapshot
        let item: Resolved
        if let catalogID = snapshot.catalogID {
            let id = MusicItemID(catalogID)
            switch snapshot.kind {
            case .album:
                var request = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: id)
                request.options = [.findEquivalents]
                guard let found = try await request.response().items.first else { throw MusicPlaybackError.notFound }
                item = .album(found)
            case .song:
                var request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: id)
                request.options = [.findEquivalents]
                guard let found = try await request.response().items.first else { throw MusicPlaybackError.notFound }
                item = .song(found)
            case .playlist:
                // A API da Apple documenta equivalência de catálogo para álbuns, músicas e videoclipes; playlists vão na consulta direta.
                let request = MusicCatalogResourceRequest<Playlist>(matching: \.id, equalTo: id)
                guard let found = try await request.response().items.first else { throw MusicPlaybackError.notFound }
                item = .playlist(found)
            case .station:
                let request = MusicCatalogResourceRequest<Station>(matching: \.id, equalTo: id)
                guard let found = try await request.response().items.first else { throw MusicPlaybackError.notFound }
                item = .station(found)
            }
        } else if snapshot.kind == .playlist, snapshot.libraryID != nil || snapshot.libraryPlaylistName != nil {
            let playlist = try await libraryPlaylist(for: snapshot, isAllowed: isAllowed)
            snapshot.libraryID = playlist.id.rawValue
            item = .playlist(playlist)
        } else {
            throw MusicPlaybackError.notPlayable
        }
        // Pequeno: guarda só os últimos itens.
        if resolved.count >= 20 { resolved.removeAll() }
        resolved[snapshot.dedupeKey] = item
        return (item, snapshot)
    }

    private func libraryPlaylist(
        for snapshot: MusicSnapshot, isAllowed: @MainActor () -> Bool
    ) async throws -> Playlist {
        if let libraryID = snapshot.libraryID {
            var request = MusicLibraryRequest<Playlist>()
            request.filter(matching: \.id, equalTo: MusicItemID(libraryID))
            if let found = try await request.response().items.first { return found }
        }
        try checkPlaybackAllowed(isAllowed)
        guard let name = snapshot.libraryPlaylistName else { throw MusicPlaybackError.notFound }
        var request = MusicLibraryRequest<Playlist>()
        request.filter(matching: \.name, contains: name)
        let exact = try await request.response().items.filter { $0.name == name }
        switch exact.count {
        case 0: throw MusicPlaybackError.notFound
        case 1: return exact[0]
        default: throw MusicPlaybackError.ambiguousPlaylist
        }
    }

    // MARK: Faixas e capa

    func tracks(for snapshot: MusicSnapshot) async throws -> [MusicTrackRow] {
        guard snapshot.kind == .album || snapshot.kind == .playlist else { return [] }
        let item: Resolved
        do { item = try await resolve(snapshot).0 } catch {
            throw await mapPlaybackError(error)
        }
        do {
            switch item {
            case .album(let album):
                let tracks = try await album.with([.tracks]).tracks ?? []
                return tracks.enumerated().map { index, track in
                    MusicTrackRow(
                        id: track.id.rawValue, number: index + 1, title: track.title,
                        artist: track.artistName, duration: track.duration)
                }
            case .playlist(let playlist):
                let full = try await playlist.with([.tracks, .entries])
                if let entries = full.entries, !entries.isEmpty {
                    return entries.enumerated().map { index, entry in
                        MusicTrackRow(
                            id: entry.id.rawValue, number: index + 1, title: entry.title,
                            artist: entry.artistName, duration: entry.duration)
                    }
                }
                return (full.tracks ?? []).enumerated().map { index, track in
                    MusicTrackRow(
                        id: track.id.rawValue, number: index + 1, title: track.title,
                        artist: track.artistName, duration: track.duration)
                }
            case .song, .station:
                return []
            }
        } catch {
            throw await mapPlaybackError(error)
        }
    }

    func catalogArtwork(for snapshot: MusicSnapshot) async -> MusicCatalogArtwork? {
        guard snapshot.catalogID != nil, let item = try? await resolve(snapshot).0 else { return nil }
        let artwork: Artwork?
        switch item {
        case .album(let value): artwork = value.artwork
        case .song(let value): artwork = value.artwork
        case .playlist(let value): artwork = value.artwork
        case .station(let value): artwork = value.artwork
        }
        guard let artwork, let url = artwork.url(width: 600, height: 600),
            let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return nil }
        return MusicCatalogArtwork(
            url: url, backgroundHex: Self.hex(artwork.backgroundColor),
            primaryTextHex: Self.hex(artwork.primaryTextColor),
            secondaryTextHex: Self.hex(artwork.secondaryTextColor))
    }

    // MARK: Busca

    /// A busca do catálogo é a mesma do Editor do Buvard (`MusicCatalogSearch`, no pacote do editor).
    func search(term: String) async throws -> [MusicSnapshot] {
        try await MusicCatalogSearch.search(term: term)
    }

    func lookup(_ snapshot: MusicSnapshot) async throws -> MusicSnapshot? {
        guard access == .granted else { return nil }
        return try await MusicCatalogSearch.lookup(snapshot)
    }

    /// `#rrggbb` em sRGB; `nil` sem cor ou sem como converter.
    private static func hex(_ color: CGColor?) -> String? {
        MusicCatalogSearch.hex(color)
    }
}
