import Foundation
import Testing

@testable import Mural

/// O brilho da ligação nova: o estado (qual ligação, quando começa e termina, qual substitui qual).
@Suite("Brilho da ligação nova")
@MainActor
struct ConnectorGlintTests {
    @Test("Começar guarda a ligação; vale por 0,5 s mais a folga e depois não toca mais")
    func startKeepsTheConnectorAndTheWindow() throws {
        let glint = ConnectorGlint()
        let id = UUID()
        glint.start(id, now: 10)
        let current = try #require(glint.current)
        #expect(current.connectorID == id)
        #expect(current.isActive(at: 10) && current.isActive(at: 10.7))
        #expect(!current.isActive(at: 10.85) && !current.isActive(at: 60))
        #expect(ConnectorGlint.duration <= 0.5)
    }

    @Test("Um brilho novo substitui o anterior, e encerrar o velho não apaga o novo")
    func newerGlintReplacesTheOlder() throws {
        let glint = ConnectorGlint()
        glint.start(UUID(), now: 1)
        let first = try #require(glint.current)
        let other = UUID()
        glint.start(other, now: 1.1)
        let second = try #require(glint.current)
        #expect(second.serial != first.serial && second.connectorID == other)

        glint.finish(first.serial)
        #expect(glint.current == second)
        glint.finish(second.serial)
        #expect(glint.current == nil)
    }

    @Test("O brilho termina sozinho, um pouco depois do fim da animação")
    func endsByItself() async throws {
        let glint = ConnectorGlint()
        glint.start(UUID())
        #expect(glint.current != nil)
        let deadline = ContinuousClock.now + .seconds(10)
        while glint.current != nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(glint.current == nil)
    }
}
