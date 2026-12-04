import AppIntents
import MuralKit
import Testing

@testable import Mural

@Suite("Abrir Mural nos Atalhos", .serialized)
@MainActor
struct OpenBoardIntentTests {
    @Test("A ação usa a aba existente e pede a janela com o nome atual")
    func opensExistingRoute() async throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(name: "Nome atual", items: [])
        var windowRequests = 0
        env.tabs.registerWindowOpener { windowRequests += 1 }
        let tab = try #require(env.tabs.open(.saved(id), title: "Nome atual"))
        let intent = OpenBoardIntent(tabs: env.tabs, library: env.library)
        intent.target = BoardEntity(id: id.rawValue, name: "Nome antigo")

        _ = try await intent.perform()

        #expect(env.tabs.selected?.id == tab.id)
        #expect(env.tabs.tabs.count == 1)
        #expect(env.tabs.selected?.title == "Nome atual")
        #expect(windowRequests == 1)
        await env.finish()
    }

    @Test("Uma entidade apagada ou recebida não abre uma aba", arguments: [false, true])
    func rejectsUnavailableBoard(received: Bool) async throws {
        let env = try SyncEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(name: "Mural", items: [], database: received ? .shared : nil)
        if !received { try await env.library.deleteBoard(.saved(id)) }
        var windowRequests = 0
        env.tabs.registerWindowOpener { windowRequests += 1 }
        let intent = OpenBoardIntent(tabs: env.tabs, library: env.library)
        intent.target = BoardEntity(id: id.rawValue, name: "Mural")

        await #expect(throws: BoardLibraryError.unavailableRoute(.saved(id))) {
            _ = try await intent.perform()
        }

        #expect(env.tabs.tabs.isEmpty)
        #expect(windowRequests == 0)
    }
}
