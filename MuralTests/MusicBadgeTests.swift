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
}
