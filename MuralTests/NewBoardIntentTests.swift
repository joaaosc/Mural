import AppIntents
import MuralKit
import Testing

@testable import Mural

@Suite("Novo Mural nos Atalhos", .serialized)
@MainActor
struct NewBoardIntentTests {
    @Test("A criação aplica o nome como no menu e abre o mural salvo", arguments: ["  Viagem  ", "   "])
    func createsAndOpensBoard(name: String) async throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        var windowRequests = 0
        env.tabs.registerWindowOpener { windowRequests += 1 }
        let intent = NewBoardIntent(tabs: env.tabs)
        intent.name = name

        _ = try await intent.perform()

        let selected = try #require(env.tabs.selected)
        let snapshot = try #require(try await env.library.open(selected.route))
        #expect(snapshot.manifest.name == (name == "   " ? "Mural sem título" : "Viagem"))
        #expect(env.tabs.tabs.count == 1)
        #expect(windowRequests == 1)
        await env.finish()
    }
}
