import Foundation
import MuralKit
import MuralSearch
import SwiftUI
import Testing

@testable import Mural

@MainActor
@Suite("Sessão viva do Apple Music e blindagem de metadados legados")
struct MusicLiveSessionStoreTests {
    @Test("Cache em RAM aplica LRU no teto e purga todas as caixas observáveis imediatamente")
    func lruAndPurgeAll() {
        let store = MusicLiveSessionStore(observeMemoryPressure: false)
        let firstKey = "song:catalog:0"
        let firstBox = store.box(for: firstKey)

        for index in 0..<(MusicLiveSessionStore.maximumEntries + 10) {
            store.store(MusicLiveMetadata(subtitle: "Artista \(index)"), forKey: "song:catalog:\(index)")
        }

        // Os primeiros itens saíram pelo LRU; o mais recente permanece em RAM.
        #expect(firstBox.metadata == nil)
        let lastKey = "song:catalog:\(MusicLiveSessionStore.maximumEntries + 9)"
        let lastBox = store.box(for: lastKey)
        #expect(lastBox.metadata?.subtitle == "Artista \(MusicLiveSessionStore.maximumEntries + 9)")

        store.purgeAll()
        #expect(lastBox.metadata == nil)
    }

    @Test("Duas playlists da biblioteca com o mesmo nome não dividem capa nem dados; a chave de duplicatas entre Macs não muda")
    func sameNamePlaylists() {
        let store = MusicLiveSessionStore(observeMemoryPressure: false)
        let playlists = ["p.1", "p.2"].map { MusicSnapshot(kind: .playlist, libraryPlaylistName: "Treino", libraryID: $0, title: "Treino") }
        store.store(MusicLiveMetadata(subtitle: "Primeira"), forKey: playlists[0].liveKey)
        #expect(store.box(for: playlists[0].liveKey).metadata?.subtitle == "Primeira")
        #expect(store.box(for: playlists[1].liveKey).metadata == nil)
        #expect(playlists[0].dedupeKey == playlists[1].dedupeKey)
        let song = MusicSnapshot(kind: .song, catalogID: "1", title: "A")
        #expect(song.liveKey == song.dedupeKey)
    }

    @Test("Purga e permissão nova fazem os cartões pedirem de novo; o despejo por excesso não")
    func discardsTriggerNewRequests() {
        let store = MusicLiveSessionStore(observeMemoryPressure: false)
        var released = 0
        store.onPurge = { released += 1 }
        let kept = store.box(for: "song:catalog:guardada")
        let missing = store.box(for: "song:catalog:faltando")
        store.store(MusicLiveMetadata(subtitle: "Artista"), forKey: "song:catalog:guardada")

        store.accessGranted()
        #expect(kept.discards == 0 && kept.metadata != nil && missing.discards == 1)

        store.purgeAll()
        #expect(kept.discards == 1 && missing.discards == 2 && released == 1)

        for index in 0...MusicLiveSessionStore.maximumEntries {
            store.store(MusicLiveMetadata(subtitle: "\(index)"), forKey: "song:catalog:\(index)")
        }
        #expect(store.box(for: "song:catalog:0").discards == 0)
    }

    @Test("Uma falha vale por cinco minutos e some com a permissão nova")
    func failuresExpire() {
        let store = MusicLiveSessionStore(observeMemoryPressure: false)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        store.markFailed("album:catalog:1", at: start)
        #expect(store.hasRecentFailure("album:catalog:1", now: start.addingTimeInterval(299)))
        #expect(!store.hasRecentFailure("album:catalog:1", now: start.addingTimeInterval(300)))
        store.accessGranted()
        #expect(!store.hasRecentFailure("album:catalog:1", now: start))
    }

    @Test("Falha de rede: os itens pedem de novo sozinhos, e o que chegou nesse meio-tempo fica")
    func networkFailureRetries() async {
        let store = MusicLiveSessionStore(observeMemoryPressure: false, retryDelay: .milliseconds(20))
        let waiting = store.box(for: "song:catalog:1")
        let arrived = store.box(for: "song:catalog:2")
        store.markUnreachable(["song:catalog:1", "song:catalog:2"])
        #expect(store.hasRecentFailure("song:catalog:1"))
        store.store(MusicLiveMetadata(subtitle: "Artista"), forKey: "song:catalog:2")

        await waitUntil("a nova tentativa") { waiting.discards == 1 }
        #expect(!store.hasRecentFailure("song:catalog:1"))
        #expect(arrived.discards == 0 && arrived.metadata != nil)
    }

    @Test("Resultados de busca não tiram a capa do que está na tela; ao sair da tela, o excesso é solto")
    func visibleItemsSurviveEviction() {
        let store = MusicLiveSessionStore(observeMemoryPressure: false)
        let onScreen = store.box(for: "album:catalog:tela")
        store.retain("album:catalog:tela")
        store.store(MusicLiveMetadata(subtitle: "Na tela"), forKey: "album:catalog:tela")
        for index in 0..<(MusicLiveSessionStore.maximumEntries + 10) {
            store.store(MusicLiveMetadata(subtitle: "\(index)"), forKey: "song:catalog:\(index)")
        }
        #expect(onScreen.metadata != nil)
        #expect(store.box(for: "song:catalog:0").metadata == nil)

        store.release("album:catalog:tela")
        #expect(onScreen.metadata == nil)
    }

    @Test("Revogar consentimento remoto expurga imediatamente o cache em RAM do MusicKit")
    func consentRevocationPurgesLiveStore() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralMusicConsent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let key = "album:catalog:99999"
        let box = MusicLiveSessionStore.shared.box(for: key)
        MusicLiveSessionStore.shared.store(MusicLiveMetadata(subtitle: "Artista Vivo"), forKey: key)
        #expect(box.metadata?.subtitle == "Artista Vivo")

        let consent = RemoteContentConsent(directory: directory)
        consent.block(BoardID())

        #expect(box.metadata == nil)
    }

    @Test("Paleta editorial escolhe tons deterministicamente sem depender de hashValue")
    func editorialPaletteIsDeterministic() throws {
        let uuid = try #require(UUID(uuidString: "0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9"))
        let toneByUUID = MusicEditorialPalette.tone(for: nil, seedID: uuid, fallbackKey: "qualquer")
        #expect(toneByUUID == MusicEditorialPalette.tones[Int(uuid.uuid.0) % MusicEditorialPalette.tones.count])
        #expect(toneByUUID == MusicEditorialPalette.tone(for: nil, seedID: uuid, fallbackKey: "outra-chave"))

        let toneByColor = MusicEditorialPalette.tone(for: .blue, seedID: uuid, fallbackKey: "x")
        #expect(toneByColor == MusicEditorialPalette.tones[0])

        let byteA = MusicEditorialPalette.stableByte(of: "song:catalog:42")
        let byteB = MusicEditorialPalette.stableByte(of: "song:catalog:42")
        #expect(byteA == byteB)
    }

    @Test("Particionamento em lotes respeita teto de 25 IDs")
    func batchChunking() {
        let ids = Array(1...53)
        let chunks = MusicLiveSessionStore.chunks(of: ids, size: MusicLiveSessionStore.batchChunkSize)
        #expect(chunks.map(\.count) == [25, 25, 3])
        #expect(chunks.flatMap { $0 } == ids)
    }

    @Test("Superfícies de leitura, busca, acessibilidade e compartilhamento ignoram campos legados de catálogo")
    func surfacesIgnoreLegacyCatalogFields() {
        let legacy = MusicSnapshot(
            kind: .song, catalogID: "77", storefront: "br", libraryID: "LIB-9",
            url: URL(string: "https://music.apple.com/br/song/77"), title: "Título da Pessoa",
            subtitle: "Artista Legado Secreto", albumTitle: "Álbum Legado Secreto",
            artworkTemplate: "https://is1-ssl.mzstatic.com/{w}x{h}.{f}", artworkFile: "capa-antiga.jpg",
            backgroundHex: "#0000ff", primaryTextHex: "#ffffff", secondaryTextHex: "#cccccc",
            trackCount: 14, releaseDate: "1999-05-01", duration: 245)
        let item = BoardItem(kind: .music, title: "Título da Pessoa", music: legacy)

        // Acessibilidade: apenas tipo, nunca artista legado.
        #expect(legacy.spokenDetails == ["Música"])
        let voiceOver = CardAccessibilityValue.text(for: item)
        #expect(voiceOver.contains("Música"))
        #expect(!voiceOver.contains("Artista Legado Secreto"))

        // Busca: nunca indexa subtitle nem albumTitle legados.
        let docs = SearchDocument.documents(
            for: Board(items: [item]), boardID: BoardID(), boardName: "Mural", updatedAt: .now)
        let musicDoc = docs.first { $0.id == .item(docs[0].boardID, item.id) }
        let musicField = musicDoc?.fields[.music] ?? ""
        #expect(musicField.contains("Título da Pessoa"))
        #expect(!musicField.contains("Artista Legado Secreto"))
        #expect(!musicField.contains("Álbum Legado Secreto"))

        // Compartilhar nota (NotesRichText): nunca expõe subtitle legado.
        let sharedNote = NotesRichText.attributedString(for: [.card(.music(legacy), title: legacy.title)]) { _ in nil }.string
        #expect(sharedNote.contains("Título da Pessoa"))
        #expect(sharedNote.contains("https://music.apple.com/br/song/77"))
        #expect(!sharedNote.contains("Artista Legado Secreto"))
    }
}
