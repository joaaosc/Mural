#if DEBUG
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
        // Pasta temporária: `store(arguments:)` apagaria a pasta dos testes de interface no contêiner do app.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("MuralSeed-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        LaunchConfiguration.seedUnreadableBoard(in: root, arguments: ["-uiTesting", "-uiTestingUnreadableBoard"])
        let report = try await BoardLibrary(rootDirectory: root).listSavedReport()
        #expect(report.unreadable.map(\.packageName) == ["00000000-0000-0000-0000-0000000000AA.mural"])
    }
}
#endif
