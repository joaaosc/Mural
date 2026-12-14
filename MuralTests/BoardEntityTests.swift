import AppIntents
import MuralKit
import Testing

@testable import Mural

@Suite("Murais nos Atalhos: consulta", .serialized)
@MainActor
struct BoardEntityTests {
    @Test("A busca usa parte do nome e ignora acento e maiúscula")
    func matchesLibrarySearch() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let viagem = try await env.seed(name: "Viagem a Lisboa", items: [])
        let ferias = try await env.seed(name: "Férias", items: [])
        let query = BoardEntityQuery(library: env.library)

        #expect(try await query.entities(matching: "Viagem").map(\.id) == [viagem.rawValue])
        #expect(try await query.entities(matching: "VIAGEM").map(\.id) == [viagem.rawValue])
        #expect(try await query.entities(matching: "ferias").map(\.id) == [ferias.rawValue])
    }

    @Test("O mural apagado não permanece na consulta nem nos identificadores")
    func omitsDeletedBoard() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(name: "Viagem a Lisboa", items: [])
        let query = BoardEntityQuery(library: env.library)
        #expect(try await query.entities(for: [id.rawValue]).count == 1)

        try await env.library.deleteBoard(.saved(id))

        #expect(try await query.entities(matching: "Viagem").isEmpty)
        #expect(try await query.entities(for: [id.rawValue, UUID()]).isEmpty)
    }

    @Test("Murais recebidos de outra pessoa ficam fora das sugestões e da busca")
    func excludesReceivedBoards() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let own = try await env.seed(name: "Próprio", items: [], database: .private)
        let received = try await env.seed(name: "Recebido", items: [], database: .shared)
        let query = BoardEntityQuery(library: env.library)

        #expect(try await query.suggestedEntities().contains { $0.id == own.rawValue })
        #expect(try await query.entities(for: [received.rawValue]).isEmpty)
        #expect(try await query.entities(matching: "Recebido").isEmpty)
    }

    @Test("Murais importados de arquivos ficam fora do Spotlight e das sugestões")
    func excludesImportedBoards() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let own = try await env.seed(name: "Local próprio", items: [])
        let imported = try await env.seed(name: "Importado", items: [])
        var consent = RemoteContentConsentStore(directory: await env.library.rootDirectory)
        try consent.blockStrictly(imported)
        let query = BoardEntityQuery(library: env.library)

        #expect(try await query.suggestedEntities().contains { $0.id == own.rawValue })
        #expect(try await query.entities(for: [imported.rawValue]).isEmpty)
        #expect(try await query.entities(matching: "Importado").isEmpty)
    }
}
