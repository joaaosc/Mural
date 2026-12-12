import Foundation
import Testing

@testable import Mural

@Suite("Tocador de áudio dos cartões", .serialized)
@MainActor
struct AudioPlaybackControllerTests {
    private let url = URL(fileURLWithPath: "/tmp/mural-inexistente.m4a")

    @Test("Tocar um áudio para o que estava tocando")
    func oneAtATime() {
        let player = AudioPlaybackController()
        let owner = ObjectIdentifier(player)
        let (a, b) = (UUID(), UUID())
        player.toggle(itemID: a, url: url, owner: owner)
        #expect(player.isPlaying(a))
        player.toggle(itemID: b, url: url, owner: owner)
        #expect(player.isPlaying(b))
        #expect(!player.isPlaying(a))
        #expect(player.currentItemID == b)
    }

    @Test("Arquivo inexistente não fica tocando: o tocador para e avisa")
    func missingFileStops() async {
        let player = AudioPlaybackController()
        var failures = 0
        player.toggle(itemID: UUID(), url: url, owner: ObjectIdentifier(player)) { failures += 1 }
        for _ in 0..<100 where player.currentItemID != nil { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(player.currentItemID == nil)
        #expect(!player.isPlaying)
        #expect(failures == 1)
    }

    @Test("O histórico de arquivos ausentes tem limite")
    func missingFilesAreBounded() async {
        let cache = AudioDurationCache()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for index in 0...128 {
            _ = await cache.state(for: folder.appendingPathComponent(String(index)))
        }
        #expect(cache.cachedState(for: folder.appendingPathComponent("0")) == nil)
        #expect(cache.cachedState(for: folder.appendingPathComponent("128")) == .missing)
    }

    @Test("Tocar de novo o mesmo pausa e retoma")
    func pauseResume() {
        let player = AudioPlaybackController()
        let id = UUID()
        player.toggle(itemID: id, url: url, owner: ObjectIdentifier(player))
        player.toggle(itemID: id, url: url, owner: ObjectIdentifier(player))
        #expect(!player.isPlaying(id))
        #expect(player.currentItemID == id)
        player.toggle(itemID: id, url: url, owner: ObjectIdentifier(player))
        #expect(player.isPlaying(id))
    }

    @Test("Fechar o mural dono para; o de outro dono não")
    func stopOwned() {
        let player = AudioPlaybackController()
        let mine = ObjectIdentifier(player)
        let other = ObjectIdentifier(AudioPlaybackController())
        let id = UUID()
        player.toggle(itemID: id, url: url, owner: mine)
        player.stop(ownedBy: other)
        #expect(player.isPlaying(id))
        player.stop(ownedBy: mine)
        #expect(player.currentItemID == nil)
        #expect(!player.isPlaying)
    }
}
