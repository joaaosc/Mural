import CoreGraphics
import Dispatch
import Foundation
import MuralKit
import MusicKit
import Observation
import SwiftUI

/// Metadados e capa vivos de um item do Apple Music, mantidos exclusivamente em RAM na sessão atual.
/// Nunca são persistidos em `board.json`, `Previews/`, `Covers/` nem exportados.
struct MusicLiveMetadata: Equatable, Sendable {
    var artwork: Artwork?
    var subtitle: String?
    var albumTitle: String?
    var trackCount: Int?
    var duration: TimeInterval?
    var releaseDate: String?
    var backgroundHex: String?
    var primaryTextHex: String?
    var secondaryTextHex: String?

    var paperColor: Color? { Color(muralHex: backgroundHex) }

    var primaryTextColor: Color {
        Color.readable(primaryTextHex, onHex: backgroundHex) ?? .primary
    }

    var secondaryTextColor: Color {
        Color.readable(secondaryTextHex, onHex: backgroundHex) ?? Theme.cardMetadata
    }

    /// Linha curta sob o título usando apenas dados vivos em RAM.
    func detailLine(for kind: MusicItemKind) -> String {
        guard let value = detailValue(for: kind) else { return kind.displayName }
        return String(
            localized: "\(kind.displayName) · \(value)",
            comment: "Linha do cartão de música. Os valores são o tipo e o detalhe, como Álbum · 12 faixas.")
    }

    func detailValue(for kind: MusicItemKind) -> String? {
        switch kind {
        case .album:
            guard let trackCount, trackCount >= 0 else { return nil }
            return String(localized: "\(trackCount) faixas", comment: "Quantas faixas tem o álbum; o valor é a quantidade")
        case .song:
            guard let duration, duration >= 0, duration <= MusicSnapshot.maxDisplayedDuration else { return nil }
            return MusicSnapshot.clock(duration)
        case .playlist, .station:
            return nil
        }
    }

    var releaseYear: String? {
        guard let prefix = releaseDate?.prefix(4), prefix.count == 4, prefix.allSatisfy(\.isASCII), prefix.allSatisfy(\.isNumber)
        else { return nil }
        return String(prefix)
    }
}

/// Caixa observável individual por item de música (`dedupeKey`): atualizar um cartão não invalida os outros cartões do mural.
@MainActor
@Observable
final class MusicLiveEntryBox {
    private(set) var metadata: MusicLiveMetadata?
    /// Sobe quando vale pedir de novo: a purga jogou o item fora ou a permissão do Apple Music acabou de sair.
    private(set) var discards = 0

    fileprivate func update(_ value: MusicLiveMetadata?) {
        if metadata != value { metadata = value }
    }

    fileprivate func discard() {
        update(nil)
        discards &+= 1
    }
}

/// Cache somente em RAM das capas (`MusicKit.Artwork`) e metadados vivos do Apple Music para a sessão atual.
///
/// - Nunca grava nada em disco.
/// - Nunca pede autorização ao usuário (`MusicAuthorization.request()`); só consulta rede quando `remoteContentAllowed == true` e
///   `MusicAuthorization.currentStatus == .authorized`.
/// - Expurga imediatamente sob pressão de memória (`isolated deinit`) ou quando o consentimento remoto de um mural é revogado.
@MainActor
final class MusicLiveSessionStore {
    static let shared = MusicLiveSessionStore()

    /// Teto de entradas em RAM fora da tela (eviction LRU).
    static let maximumEntries = 150
    /// Limite de IDs por requisição em lote à Apple Music API.
    static let batchChunkSize = 25
    /// Janela curta para agrupar cartões montados no mesmo quadro de abertura de mural.
    private static let batchCoalesceDelay: Duration = .milliseconds(60)
    /// Por quanto tempo um item que falhou não é pedido de novo.
    static let failureLifetime: TimeInterval = 300

    /// Quem mais guarda itens do Apple Music em memória (o tocador) os solta junto com a purga.
    var onPurge: (() -> Void)?

    private var boxes: [String: MusicLiveEntryBox] = [:]
    private var lruOrder: [String] = []
    private var pendingSnapshots: [String: MusicSnapshot] = [:]
    private var inFlightKeys: Set<String> = []
    private var failures: [String: Date] = [:]
    /// Quantas buscas seguidas falharam por item, para espaçar as novas tentativas.
    private var failedAttempts: [String: Int] = [:]
    private var retryTasks: [UUID: Task<Void, Never>] = [:]
    private let retryDelay: Duration
    /// Quantas views à vista mostram cada item: o que está na tela não sai no despejo por excesso.
    private var visible: [String: Int] = [:]
    private var batchScheduleTask: Task<Void, Never>?
    private var activeBatchTasks: [UUID: Task<Void, Never>] = [:]
    private var generation = 0
    private var memoryPressureSource: (any DispatchSourceMemoryPressure)?

    init(observeMemoryPressure: Bool = true, retryDelay: Duration = .seconds(30)) {
        self.retryDelay = retryDelay
        guard observeMemoryPressure else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.purgeAll()
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    isolated deinit {
        batchScheduleTask?.cancel()
        for task in activeBatchTasks.values { task.cancel() }
        for task in retryTasks.values { task.cancel() }
        memoryPressureSource?.cancel()
    }

    /// Devolve a caixa observável do item sem disparar rede.
    func box(for key: String) -> MusicLiveEntryBox {
        if let existing = boxes[key] { return existing }
        let created = MusicLiveEntryBox()
        boxes[key] = created
        return created
    }

    /// Registra metadados vivos em RAM (usado pela busca, pelo tocador e pela resolução em lote).
    func store(_ metadata: MusicLiveMetadata, forKey key: String) {
        failures[key] = nil
        failedAttempts[key] = nil
        pendingSnapshots[key] = nil
        touchLRU(key)
        box(for: key).update(metadata)
        trimLRUIfNeeded()
    }

    func record(song: Song, key: String? = nil) {
        let dedupeKey = key ?? MusicSnapshot(kind: .song, catalogID: song.id.rawValue, title: song.title).dedupeKey
        store(Self.metadata(from: song), forKey: dedupeKey)
    }

    func record(album: Album, key: String? = nil) {
        let dedupeKey = key ?? MusicSnapshot(kind: .album, catalogID: album.id.rawValue, title: album.title).dedupeKey
        store(Self.metadata(from: album), forKey: dedupeKey)
    }

    func record(playlist: Playlist, key: String? = nil) {
        let dedupeKey = key ?? MusicSnapshot(kind: .playlist, catalogID: playlist.id.rawValue, title: playlist.name).dedupeKey
        store(Self.metadata(from: playlist), forKey: dedupeKey)
    }

    func record(station: Station, key: String? = nil) {
        let dedupeKey = key ?? MusicSnapshot(kind: .station, catalogID: station.id.rawValue, title: station.name).dedupeKey
        store(Self.metadata(from: station), forKey: dedupeKey)
    }

    /// Agenda resolução em lote em RAM, somente se o mural permite conteúdo remoto e a permissão do Apple Music já foi concedida.
    func request(_ snapshot: MusicSnapshot, remoteContentAllowed: Bool) {
        guard remoteContentAllowed else { return }
        #if DEBUG
        guard !LaunchConfiguration.isUITesting else { return }
        #endif
        guard MusicAuthorization.currentStatus == .authorized else { return }
        let key = snapshot.dedupeKey
        guard boxes[key]?.metadata == nil, !inFlightKeys.contains(key), !hasRecentFailure(key) else { return }
        guard
            snapshot.catalogID != nil
                || (snapshot.kind == .playlist && (snapshot.libraryID != nil || snapshot.libraryPlaylistName != nil))
        else { return }

        pendingSnapshots[key] = snapshot
        scheduleBatchFlush()
    }

    /// Limpa imediatamente toda a memória RAM (chamado na revogação de consentimento, sob pressão de memória ou em testes).
    func purgeAll() {
        generation &+= 1
        batchScheduleTask?.cancel()
        batchScheduleTask = nil
        for task in activeBatchTasks.values { task.cancel() }
        activeBatchTasks.removeAll()
        pendingSnapshots.removeAll()
        inFlightKeys.removeAll()
        failures.removeAll()
        failedAttempts.removeAll()
        for task in retryTasks.values { task.cancel() }
        retryTasks.removeAll()
        lruOrder.removeAll()
        for box in boxes.values { box.discard() }
        onPurge?()
    }

    /// A permissão do Apple Music saiu agora: os cartões à vista, que já tinham pedido sem ela, pedem de novo.
    func accessGranted() {
        failures.removeAll()
        for box in boxes.values where box.metadata == nil { box.discard() }
    }

    func markFailed(_ key: String, at date: Date = .now) {
        failures = failures.filter { date.timeIntervalSince($0.value) < Self.failureLifetime }
        failures[key] = date
    }

    func hasRecentFailure(_ key: String, now: Date = .now) -> Bool {
        failures[key].map { now.timeIntervalSince($0) < Self.failureLifetime } ?? false
    }

    /// A busca inteira falhou (sem rede, serviço fora do ar): os cartões à vista pedem de novo sozinhos em 30 s, e o prazo dobra a
    /// cada falha seguida, até 16 minutos.
    func markUnreachable(_ keys: [String]) {
        let attempt = keys.compactMap { failedAttempts[$0] }.max() ?? 0
        for key in keys {
            markFailed(key)
            failedAttempts[key] = attempt + 1
        }
        let id = UUID()
        let wait = retryDelay * (1 << min(attempt, 5))
        retryTasks[id] = Task { [weak self] in
            do { try await Task.sleep(for: wait) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.retryTasks[id] = nil
            for key in keys where self.boxes[key]?.metadata == nil {
                self.failures[key] = nil
                self.boxes[key]?.discard()
            }
        }
    }

    /// Uma view passou a mostrar o item; cada `retain` tem o seu `release`.
    func retain(_ key: String) {
        visible[key, default: 0] += 1
    }

    func release(_ key: String) {
        guard let count = visible[key] else { return }
        visible[key] = count > 1 ? count - 1 : nil
        if count == 1 { trimLRUIfNeeded() }
    }

    // MARK: Lotes

    private func scheduleBatchFlush() {
        guard batchScheduleTask == nil else { return }
        let currentGeneration = generation
        batchScheduleTask = Task { [weak self] in
            do { try await Task.sleep(for: Self.batchCoalesceDelay) } catch { return }
            guard !Task.isCancelled, let self, self.generation == currentGeneration else { return }
            self.batchScheduleTask = nil
            self.flushPending()
        }
    }

    private func flushPending() {
        guard !pendingSnapshots.isEmpty else { return }
        let snapshots = Array(pendingSnapshots.values)
        pendingSnapshots.removeAll()
        for snapshot in snapshots {
            inFlightKeys.insert(snapshot.dedupeKey)
        }
        let taskID = UUID()
        let currentGeneration = generation
        let task = Task { [weak self] in
            defer {
                // Depois de uma purga as chaves já são do lote seguinte.
                if let self, self.generation == currentGeneration {
                    self.activeBatchTasks[taskID] = nil
                    for snapshot in snapshots { self.inFlightKeys.remove(snapshot.dedupeKey) }
                }
            }
            await self?.resolveBatch(snapshots, generation: currentGeneration)
        }
        activeBatchTasks[taskID] = task
    }

    private func resolveBatch(_ snapshots: [MusicSnapshot], generation expectedGeneration: Int) async {
        guard !Task.isCancelled, generation == expectedGeneration else { return }

        var songs: [(id: String, key: String)] = []
        var albums: [(id: String, key: String)] = []
        var playlists: [(id: String, key: String)] = []
        var stations: [(id: String, key: String)] = []
        var localPlaylists: [MusicSnapshot] = []

        for snapshot in snapshots {
            if let catalogID = snapshot.catalogID {
                switch snapshot.kind {
                case .song: songs.append((catalogID, snapshot.dedupeKey))
                case .album: albums.append((catalogID, snapshot.dedupeKey))
                case .playlist: playlists.append((catalogID, snapshot.dedupeKey))
                case .station: stations.append((catalogID, snapshot.dedupeKey))
                }
            } else if snapshot.kind == .playlist {
                localPlaylists.append(snapshot)
            }
        }

        await resolveCatalogSongs(songs, generation: expectedGeneration)
        await resolveCatalogAlbums(albums, generation: expectedGeneration)
        await resolveCatalogPlaylists(playlists, generation: expectedGeneration)
        await resolveCatalogStations(stations, generation: expectedGeneration)
        await resolveLocalPlaylists(localPlaylists, generation: expectedGeneration)
    }

    private func resolveCatalogSongs(_ items: [(id: String, key: String)], generation expected: Int) async {
        for chunk in Self.chunks(of: items, size: Self.batchChunkSize) {
            guard !Task.isCancelled, generation == expected else { return }
            let ids = chunk.map { MusicItemID($0.id) }
            do {
                var request = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: ids)
                request.options = [.findEquivalents]
                let response = try await request.response()
                guard !Task.isCancelled, generation == expected else { return }
                for entry in chunk {
                    if let song = response.item(for: MusicItemID(entry.id)) {
                        record(song: song, key: entry.key)
                    } else {
                        markFailed(entry.key)
                    }
                }
            } catch {
                guard !Task.isCancelled, generation == expected else { return }
                markUnreachable(chunk.map(\.key))
            }
        }
    }

    private func resolveCatalogAlbums(_ items: [(id: String, key: String)], generation expected: Int) async {
        for chunk in Self.chunks(of: items, size: Self.batchChunkSize) {
            guard !Task.isCancelled, generation == expected else { return }
            let ids = chunk.map { MusicItemID($0.id) }
            do {
                var request = MusicCatalogResourceRequest<Album>(matching: \.id, memberOf: ids)
                request.options = [.findEquivalents]
                let response = try await request.response()
                guard !Task.isCancelled, generation == expected else { return }
                for entry in chunk {
                    if let album = response.item(for: MusicItemID(entry.id)) {
                        record(album: album, key: entry.key)
                    } else {
                        markFailed(entry.key)
                    }
                }
            } catch {
                guard !Task.isCancelled, generation == expected else { return }
                markUnreachable(chunk.map(\.key))
            }
        }
    }

    private func resolveCatalogPlaylists(_ items: [(id: String, key: String)], generation expected: Int) async {
        // Equivalência de catálogo (.findEquivalents) é documentada apenas para músicas, álbuns e videoclipes.
        for chunk in Self.chunks(of: items, size: Self.batchChunkSize) {
            guard !Task.isCancelled, generation == expected else { return }
            let ids = chunk.map { MusicItemID($0.id) }
            do {
                let request = MusicCatalogResourceRequest<Playlist>(matching: \.id, memberOf: ids)
                let response = try await request.response()
                guard !Task.isCancelled, generation == expected else { return }
                for entry in chunk {
                    if let playlist = response.item(for: MusicItemID(entry.id)) {
                        record(playlist: playlist, key: entry.key)
                    } else {
                        markFailed(entry.key)
                    }
                }
            } catch {
                guard !Task.isCancelled, generation == expected else { return }
                markUnreachable(chunk.map(\.key))
            }
        }
    }

    private func resolveCatalogStations(_ items: [(id: String, key: String)], generation expected: Int) async {
        for chunk in Self.chunks(of: items, size: Self.batchChunkSize) {
            guard !Task.isCancelled, generation == expected else { return }
            let ids = chunk.map { MusicItemID($0.id) }
            do {
                let request = MusicCatalogResourceRequest<Station>(matching: \.id, memberOf: ids)
                let response = try await request.response()
                guard !Task.isCancelled, generation == expected else { return }
                for entry in chunk {
                    if let station = response.item(for: MusicItemID(entry.id)) {
                        record(station: station, key: entry.key)
                    } else {
                        markFailed(entry.key)
                    }
                }
            } catch {
                guard !Task.isCancelled, generation == expected else { return }
                markUnreachable(chunk.map(\.key))
            }
        }
    }

    private func resolveLocalPlaylists(_ items: [MusicSnapshot], generation expected: Int) async {
        for snapshot in items {
            guard !Task.isCancelled, generation == expected else { return }
            do {
                if let libraryID = snapshot.libraryID {
                    var request = MusicLibraryRequest<Playlist>()
                    request.filter(matching: \.id, equalTo: MusicItemID(libraryID))
                    if let found = try await request.response().items.first {
                        guard !Task.isCancelled, generation == expected else { return }
                        record(playlist: found, key: snapshot.dedupeKey)
                        continue
                    }
                }
                if let name = snapshot.libraryPlaylistName {
                    var request = MusicLibraryRequest<Playlist>()
                    request.filter(matching: \.name, contains: name)
                    let exact = try await request.response().items.filter { $0.name == name }
                    guard !Task.isCancelled, generation == expected else { return }
                    if exact.count == 1 {
                        record(playlist: exact[0], key: snapshot.dedupeKey)
                        continue
                    }
                }
                markFailed(snapshot.dedupeKey)
            } catch {
                guard !Task.isCancelled, generation == expected else { return }
                markUnreachable([snapshot.dedupeKey])
            }
        }
    }

    // MARK: Conversão e utilitários

    private func touchLRU(_ key: String) {
        if let index = lruOrder.firstIndex(of: key) { lruOrder.remove(at: index) }
        lruOrder.append(key)
    }

    private func trimLRUIfNeeded() {
        guard lruOrder.count > Self.maximumEntries else { return }
        let evicted = Set(lruOrder.filter { visible[$0] == nil }.dropLast(Self.maximumEntries))
        lruOrder.removeAll { evicted.contains($0) }
        for key in evicted { boxes[key]?.update(nil) }
    }

    nonisolated static func chunks<T>(of array: [T], size: Int) -> [[T]] {
        guard size > 0, !array.isEmpty else { return [] }
        return stride(from: 0, to: array.count, by: size).map {
            Array(array[$0..<min($0 + size, array.count)])
        }
    }

    private static func isoDay(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }

    private static func metadata(from song: Song) -> MusicLiveMetadata {
        MusicLiveMetadata(
            artwork: song.artwork,
            subtitle: song.artistName,
            albumTitle: song.albumTitle,
            duration: song.duration,
            releaseDate: song.releaseDate.map(isoDay),
            backgroundHex: MusicCatalogSearch.hex(song.artwork?.backgroundColor),
            primaryTextHex: MusicCatalogSearch.hex(song.artwork?.primaryTextColor),
            secondaryTextHex: MusicCatalogSearch.hex(song.artwork?.secondaryTextColor))
    }

    private static func metadata(from album: Album) -> MusicLiveMetadata {
        MusicLiveMetadata(
            artwork: album.artwork,
            subtitle: album.artistName,
            trackCount: album.trackCount,
            releaseDate: album.releaseDate.map(isoDay),
            backgroundHex: MusicCatalogSearch.hex(album.artwork?.backgroundColor),
            primaryTextHex: MusicCatalogSearch.hex(album.artwork?.primaryTextColor),
            secondaryTextHex: MusicCatalogSearch.hex(album.artwork?.secondaryTextColor))
    }

    private static func metadata(from playlist: Playlist) -> MusicLiveMetadata {
        MusicLiveMetadata(
            artwork: playlist.artwork,
            subtitle: playlist.curatorName,
            backgroundHex: MusicCatalogSearch.hex(playlist.artwork?.backgroundColor),
            primaryTextHex: MusicCatalogSearch.hex(playlist.artwork?.primaryTextColor),
            secondaryTextHex: MusicCatalogSearch.hex(playlist.artwork?.secondaryTextColor))
    }

    private static func metadata(from station: Station) -> MusicLiveMetadata {
        MusicLiveMetadata(
            artwork: station.artwork,
            backgroundHex: MusicCatalogSearch.hex(station.artwork?.backgroundColor),
            primaryTextHex: MusicCatalogSearch.hex(station.artwork?.primaryTextColor),
            secondaryTextHex: MusicCatalogSearch.hex(station.artwork?.secondaryTextColor))
    }
}

/// Paleta editorial própria do Buvard para capas de música no estado offline, bloqueado, capa de mural e PNG.
/// Escolha determinística por `colorTag`, `UUID` ou chave estável (jamais `hashValue`).
enum MusicEditorialPalette {
    struct Tone: Equatable, Sendable {
        let backgroundHex: String
        let foregroundHex: String
        let secondaryHex: String

        var background: Color { Color(muralHex: backgroundHex) ?? .secondary }
        var foreground: Color { Color(muralHex: foregroundHex) ?? .white }
        var secondary: Color { Color(muralHex: secondaryHex) ?? .white.opacity(0.75) }
    }

    /// Oito tons editoriais curados com contraste WCAG ≥ 4.5:1 entre fundo e texto/símbolo.
    static let tones: [Tone] = [
        Tone(backgroundHex: "#1e324a", foregroundHex: "#f5f7fa", secondaryHex: "#c9d6e8"),
        Tone(backgroundHex: "#3b2335", foregroundHex: "#fbf5f9", secondaryHex: "#e1cad9"),
        Tone(backgroundHex: "#1f3b34", foregroundHex: "#f3faf7", secondaryHex: "#c5dfd7"),
        Tone(backgroundHex: "#432d1f", foregroundHex: "#fcf6f0", secondaryHex: "#e4d1be"),
        Tone(backgroundHex: "#2a2b4a", foregroundHex: "#f5f5fc", secondaryHex: "#ced0ea"),
        Tone(backgroundHex: "#3e2723", foregroundHex: "#fbf5f4", secondaryHex: "#e3ccc8"),
        Tone(backgroundHex: "#233742", foregroundHex: "#f4f8fa", secondaryHex: "#c8dae3"),
        Tone(backgroundHex: "#333326", foregroundHex: "#fafaf2", secondaryHex: "#dbdbc7"),
    ]

    static func tone(for colorTag: TagColor?, seedID: UUID?, fallbackKey: String) -> Tone {
        if let colorTag {
            let index = Self.index(for: colorTag)
            return tones[index % tones.count]
        }
        if let seedID {
            return tones[Int(seedID.uuid.0) % tones.count]
        }
        return tones[Int(stableByte(of: fallbackKey)) % tones.count]
    }

    private static func index(for colorTag: TagColor) -> Int {
        switch colorTag {
        case .blue: 0
        case .purple: 1
        case .green: 2
        case .orange, .yellow: 3
        case .red: 5
        case .gray: 6
        }
    }

    /// Hash FNV-1a 64-bit determinístico sobre UTF-8 (estável entre execuções do processo; nunca usa `Hasher`/`hashValue`).
    static func stableByte(of text: String) -> UInt8 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return UInt8(truncatingIfNeeded: hash)
    }
}

/// Capa editorial vetorial pura (sem pixels do Apple Music) usada offline, em capas de mural e no PNG exportado.
struct MusicEditorialCover: View {
    let kind: MusicItemKind
    let tone: MusicEditorialPalette.Tone
    var symbolSize: CGFloat = 30

    var body: some View {
        ZStack {
            tone.background
            Circle()
                .strokeBorder(tone.foreground.opacity(0.14), lineWidth: 1.5)
                .padding(14)
            Image(systemName: kind.symbol)
                .font(.system(size: symbolSize, weight: .regular))
                .foregroundStyle(tone.foreground)
                .accessibilityHidden(true)
        }
    }
}

/// Pede os dados vivos de uma música enquanto a view está à vista, e de novo depois de uma purga ou da permissão.
private struct LiveMusicLoader: ViewModifier {
    let music: MusicSnapshot?

    @Environment(\.remoteContentAllowed) private var remoteContentAllowed
    @Environment(\.showsMusicArtwork) private var showsMusicArtwork

    func body(content: Content) -> some View {
        content.task(id: trigger) {
            guard let music, trigger != nil else { return }
            let store = MusicLiveSessionStore.shared
            let key = music.dedupeKey
            store.retain(key)
            defer { store.release(key) }
            store.request(music, remoteContentAllowed: true)
            // A tarefa vive enquanto a view está à vista: é ela que segura o item.
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(3_600)) }
        }
    }

    private var trigger: Trigger? {
        guard let music, remoteContentAllowed, showsMusicArtwork else { return nil }
        let key = music.dedupeKey
        return Trigger(key: key, discards: MusicLiveSessionStore.shared.box(for: key).discards)
    }

    private struct Trigger: Equatable {
        let key: String
        let discards: Int
    }
}

extension View {
    func loadsLiveMusic(_ music: MusicSnapshot?) -> some View { modifier(LiveMusicLoader(music: music)) }
}
