import Foundation
import MuralKit
import Testing

@testable import Mural

@Suite("Coleta de texto para extensões")
@MainActor
struct MuralExtensionCollectionTests {
    private actor CollectedTexts {
        private var values: [String] = []

        func append(_ texts: [String]) { values.append(contentsOf: texts) }
        func snapshot() -> [String] { values }
    }

    @MainActor
    struct Fixture {
        let directory: URL
        let defaultsName: String
        let tabs: MuralTabs
        let model: BoardModel

        var context: MuralExtensionContext { MuralExtensionContext(tabs: tabs) }

        func close() async {
            await tabs.closeAll()
            UserDefaults.standard.removePersistentDomain(forName: defaultsName)
            try? FileManager.default.removeItem(at: directory)
        }
    }

    static func makeFixture() async throws -> Fixture {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MuralExtensionCollection-\(UUID().uuidString)", isDirectory: true)
        let library = BoardLibrary(rootDirectory: directory)
        let route = try await library.createNamedBoard("Coleta")
        let registry = BoardSessionRegistry(library: library)
        let defaultsName = "MuralExtensionCollection-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: defaultsName))
        let session = BoardWindowSession(
            route: route, registry: registry, usesOnDeviceModel: false, inkDefaults: defaults)
        await session.load()
        let model = try #require(session.model)
        let tabs = MuralTabs(registry: registry, makeSession: { _ in session })
        _ = try #require(tabs.open(route))
        return Fixture(directory: directory, defaultsName: defaultsName, tabs: tabs, model: model)
    }

    @Test("Cancelar durante o último lote interrompe a coleta mesmo se o consumidor retornar normalmente", .timeLimit(.minutes(1)))
    func cancellationDuringLastBatch() async throws {
        let fixture = try await Self.makeFixture()
        let (entered, entry) = AsyncStream<CheckedContinuation<Void, Never>>.makeStream()
        var progressCount = 0
        let task = Task {
            _ = try await fixture.context.collect(
                scope: .board,
                consume: { _ in
                    await withCheckedContinuation { continuation in
                        entry.yield(continuation)
                        entry.finish()
                    }
                },
                progress: { _, _ in progressCount += 1 })
        }
        var iterator = entered.makeAsyncIterator()
        let resume = try #require(await iterator.next())
        task.cancel()
        resume.resume()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(progressCount == 0)
        await fixture.close()
    }

    @Test("Seleção vazia não entrega texto ao consumidor")
    func emptySelection() async throws {
        let fixture = try await Self.makeFixture()
        await #expect {
            _ = try await fixture.context.collect(
                scope: .selection, consume: { _ in Issue.record("Não deve compartilhar texto sem seleção") },
                progress: { _, _ in Issue.record("Não deve concluir uma coleta recusada") })
        } throws: { error in
            guard case .emptySelection = error as? MuralExtensionContext.Failure else { return false }
            return true
        }
        await fixture.close()
    }

    @Test("Texto acima do limite UTF-8 do lote é recusado antes de compartilhar")
    func oversizedText() async throws {
        let fixture = try await Self.makeFixture()
        let text = String(repeating: "é", count: MuralExtensionContext.maximumBatchBytes / 2 + 1)
        _ = try #require(fixture.model.importText(text, as: .text))
        await #expect {
            _ = try await fixture.context.collect(
                scope: .board, consume: { _ in Issue.record("Não deve compartilhar o lote acima do limite") },
                progress: { _, _ in Issue.record("Não deve concluir uma coleta recusada") })
        } throws: { error in
            guard case .limit = error as? MuralExtensionContext.Failure else { return false }
            return true
        }
        await fixture.close()
    }

    @Test("Compartilhar uma biblioteca não inclui texto de outra biblioteca aberta")
    func libraryScopeExcludesOtherOpenLibraries() async throws {
        let authorized = try await Self.makeFixture()
        let other = try await Self.makeFixture()
        let authorizedText = "Texto autorizado \(UUID().uuidString)"
        let otherText = "Texto de outra biblioteca \(UUID().uuidString)"
        _ = try #require(authorized.model.importText(authorizedText, as: .text))
        _ = try #require(other.model.importText(otherText, as: .text))
        let otherSession = try #require(other.tabs.selected?.session)
        #expect(OpenBoardSessions.shared.live.contains { $0 === otherSession })
        let collected = CollectedTexts()

        let report = try await authorized.context.collect(
            scope: .library, consume: { await collected.append($0) }, progress: { _, _ in })

        let texts = await collected.snapshot()
        #expect(texts.contains(authorizedText))
        #expect(!texts.contains(otherText))
        #expect(report.boardCount == 1)
        #expect(report.exclusions.isEmpty)
        await authorized.close()
        await other.close()
    }
}
