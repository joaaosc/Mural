import Foundation
import MuralKit
import Testing

@testable import Mural

/// `-uiTestingUnreadableBoard` deixa um pacote de mural com o manifesto estragado, para o teste de interface do aviso da galeria.
@Suite("Semente de mural ilegível")
@MainActor
struct UnreadableBoardSeedTests {
    @Test("O pacote da semente aparece como ilegível na lista da biblioteca")
    func seedAppearsAsUnreadable() async throws {
        let store = LaunchConfiguration.store(arguments: ["-uiTesting", "-uiTestingUnreadableBoard"])
        let report = try await BoardLibrary(rootDirectory: store.directory).listSavedReport()
        #expect(report.unreadable.map(\.packageName) == ["00000000-0000-0000-0000-0000000000AA.mural"])
    }
}
