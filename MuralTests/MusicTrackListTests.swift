import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Lista de faixas")
@MainActor
struct MusicTrackListTests {
    private let album = MusicSnapshot(kind: .album, catalogID: "1", title: "Álbum")

    private func rig(access: MusicAccess = .granted) -> (FakeMusic, MusicPlayback, MusicTrackList) {
        let fake = FakeMusic(arguments: [])
        fake.access = access
        return (fake, MusicPlayback(provider: fake), MusicTrackList())
    }

    @Test("Começa parada")
    func startsIdle() {
        #expect(rig().2.state == .idle)
    }

    @Test("Com acesso, carrega as faixas")
    func loadsRows() async {
        let (fake, playback, list) = rig()
        await list.load(album, playback: playback)
        #expect(list.state == .loaded(fake.trackRows))
    }

    @Test("Playlist também lista")
    func playlistLoads() async {
        let (fake, playback, list) = rig()
        await list.load(MusicSnapshot(kind: .playlist, catalogID: "2", title: "P"), playback: playback)
        #expect(list.state == .loaded(fake.trackRows))
    }

    @Test("Faixa e estação ficam escondidas")
    func songAndStationAreHidden() async {
        let (_, playback, list) = rig()
        await list.load(MusicSnapshot(kind: .song, catalogID: "3", title: "S"), playback: playback)
        #expect(list.state == .hidden)
        await list.load(MusicSnapshot(kind: .station, catalogID: "4", title: "E"), playback: playback)
        #expect(list.state == .hidden)
    }

    @Test("Sem decisão de acesso pede acesso")
    func needsAccess() async {
        let (_, playback, list) = rig(access: .notDetermined)
        await list.load(album, playback: playback)
        #expect(list.state == .needsAccess)
    }

    @Test("Acesso negado")
    func denied() async {
        let (_, playback, list) = rig(access: .denied)
        await list.load(album, playback: playback)
        #expect(list.state == .denied)
    }

    @Test("Acesso restrito não é confundido com permissão negada")
    func restrictedIsNotDenied() async {
        let (_, playback, list) = rig(access: .restricted)
        await list.load(album, playback: playback)
        #expect(list.state != .denied)
        #expect(list.state == .restricted)
    }

    @Test("allowAccess pede a permissão e carrega")
    func allowAccessLoads() async {
        let (fake, playback, list) = rig(access: .notDetermined)
        fake.accessAfterRequest = .granted
        await list.allowAccess(album, playback: playback) { true }
        #expect(fake.requestAccessCount == 1)
        #expect(list.state == .loaded(fake.trackRows))
    }

    @Test("Revogar durante a autorização do sistema não dispara a consulta ao catálogo")
    func blockedDuringAuthorization() async {
        let (fake, playback, list) = rig(access: .notDetermined)
        fake.duringAccessRequest = { [album] in
            await list.load(album, playback: playback, remoteContentAllowed: false)
        }
        defer { fake.duringAccessRequest = nil }
        await list.allowAccess(album, playback: playback) { true }
        #expect(fake.access == .granted)
        #expect(fake.trackRequests == 0)
        #expect(list.state == .blocked)
    }

    @Test("A resposta do sistema relê o consentimento antes da próxima atualização da página")
    func revokedBeforeViewUpdate() async {
        let (fake, playback, list) = rig(access: .notDetermined)
        var allowed = true
        fake.duringAccessRequest = { allowed = false }
        await list.allowAccess(album, playback: playback) { allowed }
        #expect(fake.access == .granted)
        #expect(fake.trackRequests == 0)
        #expect(list.state == .blocked)
    }

    @Test("allowAccess recusado vira denied")
    func allowAccessDenied() async {
        let (fake, playback, list) = rig(access: .notDetermined)
        fake.accessAfterRequest = .denied
        await list.allowAccess(album, playback: playback) { true }
        #expect(list.state == .denied)
    }

    @Test("Lista vazia vira unavailable")
    func emptyIsUnavailable() async {
        let (fake, playback, list) = rig()
        fake.trackRows = []
        await list.load(album, playback: playback)
        #expect(list.state == .unavailable)
    }

    @Test("Erro vira unavailable")
    func errorIsUnavailable() async {
        let (fake, playback, list) = rig()
        fake.tracksError = MusicPlaybackError.failed
        await list.load(album, playback: playback)
        #expect(list.state == .unavailable)
    }

    @Test("Indisponibilidade regional vira regionUnavailable")
    func regionErrorIsRegionUnavailable() async {
        let (fake, playback, list) = rig()
        fake.tracksError = MusicPlaybackError.regionUnavailable
        await list.load(album, playback: playback)
        #expect(list.state == .regionUnavailable)
    }

    @Test("O pedido mais novo vence, mesmo se o antigo terminar depois")
    func newestRequestWins() async {
        let (fake, playback, list) = rig()
        fake.tracksDelay = ["Lento": .milliseconds(150)]
        fake.tracksByTitle = ["Lento": [MusicTrackRow(id: "x", number: 1, title: "Velha", artist: nil, duration: nil)]]
        let slow = MusicSnapshot(kind: .album, catalogID: "5", title: "Lento")
        async let first: Void = list.load(slow, playback: playback)
        try? await Task.sleep(for: .milliseconds(30))
        await list.load(album, playback: playback)
        await first
        #expect(list.state == .loaded(fake.trackRows))
    }

    @Test("Com conteúdo remoto bloqueado, álbum fica bloqueado sem consultar catálogo nem pedir acesso")
    func remoteBlockedSkipsCatalogAndPermission() async {
        let (fake, playback, list) = rig(access: .notDetermined)
        await list.load(album, playback: playback, remoteContentAllowed: false)
        #expect(list.state == .blocked)
        await list.allowAccess(album, playback: playback) { false }
        #expect(list.state == .blocked)
        #expect(fake.requestAccessCount == 0)

        await list.load(MusicSnapshot(kind: .song, catalogID: "3", title: "S"), playback: playback, remoteContentAllowed: false)
        #expect(list.state == .hidden)
    }

    @Test("Revogar conteúdo remoto durante o carregamento descarta o resultado atrasado")
    func blockingCancelsInFlightResult() async {
        let (fake, playback, list) = rig()
        fake.tracksDelay = ["Lento": .milliseconds(150)]
        let slow = MusicSnapshot(kind: .album, catalogID: "5", title: "Lento")
        async let first: Void = list.load(slow, playback: playback, remoteContentAllowed: true)
        do { try await Task.sleep(for: .milliseconds(30)) } catch { return }
        await list.load(slow, playback: playback, remoteContentAllowed: false)
        await first
        #expect(list.state == .blocked)
    }
}
