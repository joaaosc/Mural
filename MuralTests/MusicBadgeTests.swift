import AppKit
import Testing

@testable import Mural

@Suite("Selo do Apple Music")
@MainActor
struct MusicBadgeTests {
    @Test("O selo oficial está no app, vetorial e na proporção do arquivo da Apple")
    func badgeIsBundled() throws {
        let image = try #require(NSImage(named: "ListenOnAppleMusic"))
        #expect(abs(image.size.width / image.size.height - 139.62172 / 40) < 0.01)
    }

    @Test("Cada idioma usa sua arte oficial", arguments: ["pt-BR", "en-US", "de-DE", "fr-FR", "es-ES"])
    func localizedBadge(language: String) throws {
        let name = MusicDetailContent.badgeName(for: Locale(identifier: language))
        #expect(name == (language == "pt-BR" ? "ListenOnAppleMusic" : "ListenOnAppleMusic-" + language.prefix(2)))
        let image = try #require(NSImage(named: name))
        let ratio = language == "en-US" ? 140.62 / 41 : 139.622 / 40
        #expect(abs(image.size.width / image.size.height - ratio) < 0.02)
    }
}
