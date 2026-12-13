import AppIntents
import MuralKit
import Testing

@testable import Mural

@Suite("Novo Mural nos Atalhos", .serialized)
@MainActor
struct NewBoardIntentTests {
    @Test("A criação aplica o nome como no menu e abre o mural salvo", arguments: ["  Viagem  ", "   "])
    func createsAndOpensBoard(name: String) async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let opener = DeferredWindowOpener(tabs: env.tabs)
        let intent = NewBoardIntent(tabs: env.tabs)
        intent.name = name

        _ = try await intent.perform()

        let selected = try #require(env.tabs.selected)
        let snapshot = try #require(try await env.library.open(selected.route))
        #expect(snapshot.manifest.name == (name == "   " ? "Mural sem título" : "Viagem"))
        #expect(env.tabs.tabs.count == 1)
        await waitUntil("a janela se prender") { opener.tabsWereEmptyAtAttach != nil }
        #expect(opener.requests == 1)
        #expect(opener.tabsWereEmptyAtAttach == true, "a aba só abre depois da janela, que restaura as abas guardadas")
        await env.finish()
    }
}
