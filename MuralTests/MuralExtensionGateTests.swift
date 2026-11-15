import ExtensionFoundation
import Foundation
import MuralExtensions
import Testing

@testable import Mural

/// Portão técnico das extensões locais: prova, com o app de verdade e o sandbox ligado, que o Mural acha a extensão embutida,
/// abre o processo dela e conversa por XPC. Nada aqui simula a extensão: se o sistema não a entregar, o teste falha.
@Suite("Portão: extensão embutida responde por XPC", .serialized, .timeLimit(.minutes(2)))
struct MuralExtensionGateTests {
    static let bundleIdentifier = "com.joaocosta.Mural.WordCloudExtension"

    /// O registro da extensão pelo sistema pode demorar logo depois do build: espera pela condição, não por um tempo fixo.
    static func embeddedIdentity() async throws -> AppExtensionIdentity {
        let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: .muralCommands)
        await waitUntil("extensão embutida aparecer no monitor", timeout: .seconds(20)) {
            monitor.identities.contains { $0.bundleIdentifier == Self.bundleIdentifier }
        }
        let state = monitor.state
        return try #require(
            monitor.identities.first { $0.bundleIdentifier == Self.bundleIdentifier },
            """
            identidades: \(state.identities.map(\.bundleIdentifier)), desligadas: \(state.disabledCount), \
            sem aprovação: \(state.unapprovedCount)
            """)
    }

    /// Fecha a conexão também quando o corpo falha, para não deixar o processo da extensão aberto entre os testes.
    private func withConnection(_ body: (MuralExtensionConnection) async throws -> Void) async throws {
        let connection = try await MuralExtensionConnection(identity: Self.embeddedIdentity())
        do {
            try await body(connection)
            await connection.close()
        } catch {
            await connection.close()
            throw error
        }
    }

    private static func isRemote(_ error: any Error) -> Bool {
        guard case .remote = error as? MuralExtensionConnection.Failure else { return false }
        return true
    }

    @Test("A extensão lista o comando da Nuvem de Palavras com zonas e capacidades")
    func listsCommands() async throws {
        // O nome que o monitor devolve vem do nome de exibição do alvo da extensão.
        #expect(try await Self.embeddedIdentity().localizedName == "Nuvem de Palavras")
        try await withConnection { connection in
            let response = try await connection.send(ExtensionRequest(action: .commands, runID: UUID()))
            let command = try #require(response.commands.first { $0.id == "wordcloud" })
            #expect(command.zones == [.sidebar, .menu, .menubar])
            #expect(command.capabilities == [.selection, .board, .library])
        }
    }

    @Test("Uma execução completa devolve as palavras contadas e o mesmo runID")
    func completeRun() async throws {
        try await withConnection { connection in
            let runID = UUID()
            let begin = try await connection.send(ExtensionRequest(action: .begin, runID: runID, commandID: "wordcloud"))
            #expect(begin.runID == runID)
            let append = try await connection.send(
                ExtensionRequest(action: .append, runID: runID, texts: ["mural mural nuvem"]))
            #expect(append.runID == runID)
            let finish = try await connection.send(ExtensionRequest(action: .finish, runID: runID))
            #expect(finish.runID == runID)
            #expect(finish.words == [WeightedWord(word: "mural", weight: 2), WeightedWord(word: "nuvem", weight: 1)])
        }
    }

    @Test("Comando desconhecido, runID trocado e execução cancelada devolvem erro da extensão")
    func remoteErrors() async throws {
        try await withConnection { connection in
            await #expect {
                _ = try await connection.send(ExtensionRequest(action: .begin, runID: UUID(), commandID: "desconhecido"))
            } throws: { Self.isRemote($0) }
            let runID = UUID()
            _ = try await connection.send(ExtensionRequest(action: .begin, runID: runID, commandID: "wordcloud"))
            await #expect {
                _ = try await connection.send(ExtensionRequest(action: .append, runID: UUID(), texts: ["outra"]))
            } throws: { Self.isRemote($0) }
            _ = try await connection.send(ExtensionRequest(action: .cancel, runID: runID))
            await #expect {
                _ = try await connection.send(ExtensionRequest(action: .finish, runID: runID))
            } throws: { Self.isRemote($0) }
        }
    }

    @Test("Assinatura que não atende ao requisito derruba a conversa antes de qualquer resposta valer")
    func rejectsUnmatchedSignature() async throws {
        let connection = try await MuralExtensionConnection(
            identity: Self.embeddedIdentity(),
            requirement: .isFromSameTeam(andMatchesSigningIdentifier: "com.joaocosta.Mural.OutraExtensao"))
        await #expect(throws: MuralExtensionConnection.Failure.unverifiedSignature) {
            _ = try await connection.send(ExtensionRequest(action: .commands, runID: UUID()))
        }
        await connection.close()
    }

    @Test("Depois de fechar, uma segunda conexão abre o processo de novo")
    func reopensAfterClose() async throws {
        for _ in 0..<2 {
            try await withConnection { connection in
                let response = try await connection.send(ExtensionRequest(action: .commands, runID: UUID()))
                #expect(response.commands.map(\.id) == ["wordcloud"])
            }
        }
    }
}
