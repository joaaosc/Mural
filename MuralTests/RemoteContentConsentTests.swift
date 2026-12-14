import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Permissão de conteúdo da web")
@MainActor
struct RemoteContentConsentTests {
    @Test("Links, músicas, Tempo e Mapas precisam da faixa de permissão")
    func webContentKinds() throws {
        for kind in [ItemKind.link, .music] {
            #expect(RemoteContentConsent.containsWebContent(Board(items: [BoardItem(kind: kind, title: "Conteúdo")])))
        }
        let url = try #require(URL(string: "https://example.invalid/conteudo"))
        for app in AppLinkApp.allCases {
            let item = BoardItem(
                kind: .appLink, title: "Conteúdo",
                appLink: AppLinkSnapshot(app: app, url: url, title: "Conteúdo"))
            #expect(RemoteContentConsent.containsWebContent(Board(items: [item])) == (app == .maps || app == .weather))
        }
        let storeBook = BoardItem(
            kind: .appLink, title: "Dom Casmurro",
            appLink: AppLinkSnapshot(
                app: .books, url: url, title: "Dom Casmurro",
                book: BookSnapshot(
                    author: "Machado de Assis", storeID: "123",
                    artworkTemplate: "https://is1-ssl.mzstatic.com/image/{w}x{h}bb.jpg")))
        #expect(RemoteContentConsent.containsWebContent(Board(items: [storeBook])))
        #expect(!RemoteContentConsent.containsWebContent(Board()))
        #expect(!RemoteContentConsent.containsWebContent(Board(items: [BoardItem(kind: .text, title: "Nota")])))
    }

    @Test("Mural vindo de fora pode voltar a ser bloqueado, inclusive após recuperar permissões", arguments: [false, true])
    func allowedBoardCanBeBlockedAgain(recovered: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        if recovered {
            try Data("permissões ilegíveis".utf8).write(to: directory.appendingPathComponent(RemoteContentConsentStore.fileName))
        }
        let consent = RemoteContentConsent(directory: directory)
        let id = BoardID()
        #expect(!consent.canBlock(id))
        consent.block(id)
        #expect(consent.isBlocked(id))
        #expect(!consent.canBlock(id))
        consent.allow(id)
        #expect(consent.isImported(id))
        #expect(consent.canBlock(id))
        consent.block(id)
        #expect(consent.isBlocked(id))
        #expect(!consent.canBlock(id))
        let restored = RemoteContentConsent(directory: directory)
        #expect(restored.isImported(id))
        #expect(restored.isBlocked(id))
    }
}
