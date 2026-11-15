import ExtensionFoundation
import Foundation
import Testing

@testable import Mural

/// Sonda manual, desligada por padrão: mostra o que o monitor do ponto `MuralCommands` vê de uma extensão de outro
/// desenvolvedor (o exemplo `Packages/MuralExtensions/Examples/TextStats`). Não afirma nada: só registra o estado, porque a
/// aprovação é da pessoa, na interface do sistema. Rodar com `TEST_RUNNER_MURAL_THIRD_PARTY_PROBE=1`.
@Suite(
    "Sonda: extensão de outro desenvolvedor",
    .enabled(if: ProcessInfo.processInfo.environment["MURAL_THIRD_PARTY_PROBE"] == "1"))
struct MuralExtensionThirdPartyProbeTests {
    static let exampleBundleIdentifier = "dev.example.TextStats.Extension"

    @Test("Registra identidades, extensões aguardando aprovação e desligadas")
    func recordsMonitorState() async throws {
        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .muralCommands)
        // Espera pela condição (até ~20 s): o exemplo aparecer como aprovado ou alguma extensão aguardar aprovação.
        for _ in 0..<80 {
            let state = monitor.state
            if state.unapprovedCount > 0 || state.identities.contains(where: { $0.bundleIdentifier == Self.exampleBundleIdentifier }) {
                break
            }
            try await Task.sleep(for: .milliseconds(250))
        }
        let state = monitor.state
        print(
            """
            SONDA-TERCEIRO identidades: \(state.identities.map(\.bundleIdentifier)) \
            unapprovedCount: \(state.unapprovedCount) disabledCount: \(state.disabledCount)
            """)
    }
}
