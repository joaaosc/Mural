import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Abrir e rodar links de app")
@MainActor
struct AppLinkOpenerTests {
    private func snapshot(_ text: String) throws -> AppLinkSnapshot {
        let url = try #require(URL(string: text))
        return try #require(AppLinkClassifier.classify(url)).snapshot
    }

    @Test("Rodar só vale em mural próprio e para shortcuts://")
    func canRun() throws {
        let local = try snapshot("shortcuts://run-shortcut?name=Resumo")
        #expect(AppLinkOpener.canRun(local, ownBoard: true))
        #expect(!AppLinkOpener.canRun(local, ownBoard: false))
        #expect(!AppLinkOpener.canRun(try snapshot("https://www.icloud.com/shortcuts/abc"), ownBoard: true))
        #expect(!AppLinkOpener.canRun(try snapshot("applenotes://showNote?identifier=A"), ownBoard: true))
    }

    @Test("Em mural recebido, rodar é recusado e nada é aberto")
    func refusedInReceivedBoard() throws {
        var opened: [URL] = []
        let outcome = AppLinkOpener.run(
            try snapshot("shortcuts://run-shortcut?name=Resumo"), ownBoard: false,
            opener: {
                opened.append($0)
                return true
            },
            launchApp: { _ in true })
        #expect(outcome == .refused)
        #expect(opened.isEmpty)
    }

    @Test("Abrir um atalho em mural recebido mostra o atalho, não o roda")
    func openShowsShortcut() throws {
        var opened: [URL] = []
        let outcome = AppLinkOpener.open(
            try snapshot("shortcuts://run-shortcut?name=Resumo"), ownBoard: false,
            opener: {
                opened.append($0)
                return true
            },
            launchApp: { _ in true })
        #expect(outcome == .opened)
        #expect(opened.first?.host == "open-shortcut")
        #expect(opened.first?.absoluteString.contains("name=Resumo") == true)
    }

    @Test("Rodar usa run-shortcut mesmo com o link de abrir")
    func runURL() throws {
        let url = AppLinkOpener.runURL(for: try snapshot("shortcuts://open-shortcut?name=Resumo"))
        #expect(url?.host == "run-shortcut")
    }

    @Test("Falha do sistema abre o app e devolve o aviso")
    func failure() throws {
        var launched: [AppleApp] = []
        let outcome = AppLinkOpener.open(
            try snapshot("applenotes://showNote?identifier=A"), ownBoard: true, opener: { _ in false },
            launchApp: {
                launched.append($0)
                return true
            })
        guard case .failed(let message) = outcome else {
            Issue.record("esperava falha")
            return
        }
        #expect(message.contains("não abriu"))
        #expect(launched == [.notes])
    }
}
