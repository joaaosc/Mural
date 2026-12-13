import AppIntents
import AppKit
import MuralKit
import Testing

@testable import Mural

@Suite("Abrir Mural nos Atalhos", .serialized)
@MainActor
struct OpenBoardIntentTests {
    @Test("A ação usa a aba existente e pede a janela com o nome atual")
    func opensExistingRoute() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(name: "Nome atual", items: [])
        let opener = DeferredWindowOpener(tabs: env.tabs)
        let tab = try #require(env.tabs.open(.saved(id), title: "Nome atual"))
        let intent = OpenBoardIntent(tabs: env.tabs, library: env.library)
        intent.target = BoardEntity(id: id.rawValue, name: "Nome antigo")

        _ = try await intent.perform()

        #expect(env.tabs.selected?.id == tab.id)
        #expect(env.tabs.tabs.count == 1)
        #expect(env.tabs.selected?.title == "Nome atual")
        #expect(opener.requests == 1)
        await env.finish()
    }

    @Test("Aberta a frio, a ação espera a janela antes de abrir a aba: a restauração das abas guardadas ainda vê o modelo vazio")
    func waitsForTheWindowBeforeOpening() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(name: "Viagem", items: [])
        let opener = DeferredWindowOpener(tabs: env.tabs)
        let intent = OpenBoardIntent(tabs: env.tabs, library: env.library)
        intent.target = BoardEntity(id: id.rawValue, name: "Viagem")

        _ = try await intent.perform()

        await waitUntil("a janela se prender") { opener.tabsWereEmptyAtAttach != nil }
        #expect(opener.tabsWereEmptyAtAttach == true)
        #expect(env.tabs.tabs.map(\.boardID) == [id])
        #expect(env.tabs.selected?.boardID == id)
        await env.finish()
    }

    @Test("Uma entidade apagada ou recebida não abre uma aba", arguments: [false, true])
    func rejectsUnavailableBoard(received: Bool) async throws {
        let env = try LocalBoardTestEnvironment()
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

/// A janela do mural numa abertura a frio: o pedido de abrir só a prende ao modelo depois de alguns milissegundos (fora da
/// tela, nunca ativada) e anota se já havia abas nesse instante, que é quando a janela real restaura as abas guardadas.
@MainActor
final class DeferredWindowOpener {
    private(set) var requests = 0
    private(set) var tabsWereEmptyAtAttach: Bool?
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)

    init(tabs: MuralTabs, delay: Duration = .milliseconds(150)) {
        window.isReleasedWhenClosed = false
        tabs.registerWindowOpener { [weak self, weak tabs] in
            self?.requests += 1
            Task { @MainActor in
                do { try await Task.sleep(for: delay) } catch { return }
                guard let self, let tabs else { return }
                self.tabsWereEmptyAtAttach = tabs.tabs.isEmpty
                _ = tabs.attach(self.window)
            }
        }
    }
}
