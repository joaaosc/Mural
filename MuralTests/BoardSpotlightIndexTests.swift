import AppIntents
import CoreSpotlight
import Dispatch
import MuralKit
import Testing

@testable import Mural

@Suite("Murais no Spotlight", .serialized)
@MainActor
struct BoardSpotlightIndexTests {
    @Test("O item indexado tem identidade e título, sem conteúdo de cartões")
    func indexesOnlyIdentityAndName() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(
            name: "Viagem", items: [BoardItem(kind: .sticky, title: "Segredo", text: "Conteúdo privado")])
        let entities = try await BoardEntityQuery(library: env.library).entities(for: [id.rawValue])
        let entity = try #require(entities.first)
        let item = await CSSearchableItem(appEntity: entity)

        #expect(entity.id == id.rawValue)
        #expect(entity.name == "Viagem")
        #expect(item.attributeSet.title == "Viagem")
        #expect(item.attributeSet.textContent == nil)
        #expect(item.attributeSet.contentDescription == nil)
        #expect(item.attributeSet.keywords == nil)
        #expect(item.attributeSet.thumbnailData == nil)
        #expect(item.attributeSet.thumbnailURL == nil)
        #expect(item.attributeSet.contentURL == nil)
        #expect(Set(Mirror(reflecting: entity).children.compactMap(\.label)) == ["id", "name"])
    }

    @Test("O índice acompanha início, criação, renomeação e exclusão")
    func observesLibraryChanges() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let recorder = SpotlightRecorder()
        let index = BoardSpotlightIndex(tabs: env.tabs, settle: .zero) {
            dispatchPrecondition(condition: .notOnQueue(.main))
            await recorder.record($0)
        }
        index.start()
        await waitUntil("a indexação inicial") { !recorder.snapshots.isEmpty }

        try await env.tabs.createBoard(named: "Viagem")
        let route = try #require(env.tabs.selected?.route)
        let id = try #require(env.tabs.selected?.boardID)
        await waitUntil("o mural criado no índice") { recorder.latest.contains { $0.id == id.rawValue && $0.name == "Viagem" } }

        await env.finish()
        var snapshot = try #require(try await env.library.open(route))
        snapshot.manifest.name = "Lisboa"
        try await env.library.repository(for: route).save(snapshot)
        env.tabs.libraryDidChange()
        await waitUntil("o nome atualizado no índice") { recorder.latest.contains { $0.id == id.rawValue && $0.name == "Lisboa" } }

        try await env.library.deleteBoard(route)
        env.tabs.libraryDidChange()
        await waitUntil("o mural apagado fora do índice") { !recorder.latest.contains { $0.id == id.rawValue } }
    }

    @Test("Mudanças durante a indexação são processadas em série e a versão final prevalece")
    func serializesRefreshes() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let recorder = SpotlightRecorder()
        recorder.suspendFirst = true
        let index = BoardSpotlightIndex(tabs: env.tabs, settle: .zero) { entities in
            await recorder.record(entities)
        }
        let first = Task { await index.refresh() }
        await waitUntil("a primeira gravação suspensa") { recorder.suspended != nil }
        let id = try await env.seed(name: "Mais recente", items: [])
        let second = Task { await index.refresh() }
        await Task.yield()
        #expect(recorder.snapshots.count == 1)
        recorder.suspended?.resume()
        await first.value
        await second.value
        #expect(recorder.snapshots.count == 2)
        #expect(recorder.latest.contains { $0.id == id.rawValue })
    }

    @Test("Gravações em sequência dentro da espera viram uma leitura só")
    func coalescesChangesDuringSettle() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let recorder = SpotlightRecorder()
        let index = BoardSpotlightIndex(tabs: env.tabs, settle: .milliseconds(500)) { await recorder.record($0) }

        let first = Task { await index.refresh() }
        await Task.yield()
        let id = try await env.seed(name: "Mais recente", items: [])
        let second = Task { await index.refresh() }
        await first.value
        await second.value

        #expect(recorder.snapshots.count == 1)
        #expect(recorder.latest.contains { $0.id == id.rawValue })
    }

    @Test("Mudanças que preservam nomes e identificadores não regravam o índice")
    func skipsUnchangedNames() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let recorder = SpotlightRecorder()
        let index = BoardSpotlightIndex(tabs: env.tabs, settle: .zero) { await recorder.record($0) }
        await index.refresh()
        await index.refresh()
        #expect(recorder.snapshots.count == 1)
    }

    @Test("Uma falha de indexação não impede a atualização seguinte")
    func retriesAfterFailure() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let recorder = SpotlightRecorder()
        let index = BoardSpotlightIndex(tabs: env.tabs, settle: .zero) { entities in
            await recorder.record(entities)
            if await recorder.snapshots.count == 1 { throw CocoaError(.fileWriteUnknown) }
        }
        await index.refresh()
        let id = try await env.seed(name: "Viagem", items: [])
        await index.refresh()

        #expect(recorder.snapshots.count == 2)
        #expect(recorder.latest.contains { $0.id == id.rawValue })
    }

    @Test("A instalação não registra murais de teste no Spotlight do Mac")
    func skipsInstallationInTests() throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        #expect(WelcomePolicy.isRunningTests)
        #expect(BoardSpotlightIndex.install(tabs: env.tabs) == nil)
    }

    @Test("Uma falha invalida o conjunto anterior mesmo se o nome voltar ao original")
    func retriesWhenNamesReturnAfterFailure() async throws {
        let env = try LocalBoardTestEnvironment()
        defer { env.removeFiles() }
        let id = try await env.seed(name: "Original", items: [])
        let recorder = SpotlightRecorder()
        let index = BoardSpotlightIndex(tabs: env.tabs, settle: .zero) { entities in
            await recorder.record(entities)
            if await recorder.snapshots.count == 2 { throw CocoaError(.fileWriteUnknown) }
        }
        await index.refresh()
        for name in ["Alterado", "Original"] {
            var snapshot = try #require(try await env.library.open(.saved(id)))
            snapshot.manifest.name = name
            try await env.library.repository(for: .saved(id)).save(snapshot)
            await index.refresh()
        }

        #expect(recorder.snapshots.count == 3)
        #expect(recorder.latest.contains { $0.id == id.rawValue && $0.name == "Original" })
    }
}

@MainActor
private final class SpotlightRecorder {
    var snapshots: [[BoardEntity]] = []
    var suspendFirst = false
    var suspended: CheckedContinuation<Void, Never>?
    var latest: [BoardEntity] { snapshots.last ?? [] }

    func record(_ entities: [BoardEntity]) async {
        snapshots.append(entities)
        if suspendFirst && snapshots.count == 1 {
            await withCheckedContinuation { suspended = $0 }
        }
    }
}
