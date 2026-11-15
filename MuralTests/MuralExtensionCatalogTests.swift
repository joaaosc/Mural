import ExtensionFoundation
import Foundation
import MuralExtensions
import Testing
import os

@testable import Mural

/// Usa a identidade real da extensão embutida (o sistema não deixa criar uma falsa) e decide por injeção se ela conta como a do
/// Mural ou como de outro desenvolvedor.
@Suite("Catálogo de comandos das extensões", .serialized, .timeLimit(.minutes(2)))
@MainActor
struct MuralExtensionCatalogTests {
    private let command = ExtensionCommand(
        id: "contar", title: "Contar", symbol: "number", zones: [.menu], capabilities: [.board])

    private func makeCatalog(isOwn: Bool, loads: OSAllocatedUnfairLock<[String]>) throws -> (MuralExtensionCatalog, UserDefaults) {
        let defaults = try #require(UserDefaults(suiteName: "MuralExtensionCatalogTests-\(UUID().uuidString)"))
        let command = command
        let catalog = MuralExtensionCatalog(
            defaults: defaults, isOwn: { _ in isOwn },
            load: { identity in
                loads.withLock { $0.append(identity.id) }
                return [command]
            })
        return (catalog, defaults)
    }

    @Test("Extensão de outro desenvolvedor não é aberta na abertura do app, só no pedido explícito")
    func thirdPartyIsNotQueriedOnStart() async throws {
        let identity = try await MuralExtensionGateTests.embeddedIdentity()
        let loads = OSAllocatedUnfairLock(initialState: [String]())
        let (catalog, defaults) = try makeCatalog(isOwn: false, loads: loads)
        catalog.start()
        await waitUntil("monitor entregar a identidade", timeout: .seconds(20)) { catalog.identities.contains(identity) }
        #expect(loads.withLock { $0 }.isEmpty)
        #expect(catalog.entries.isEmpty)

        try await catalog.refresh(identity)
        #expect(loads.withLock { $0 } == [identity.id])
        #expect(catalog.entries.map(\.command) == [command])

        // Na próxima abertura, os comandos vêm do cache, sem abrir o processo.
        let reopened = MuralExtensionCatalog(
            defaults: defaults, isOwn: { _ in false },
            load: { _ in
                Issue.record("Não deve abrir o processo de terceiro na abertura")
                return []
            })
        await reopened.update([identity])
        #expect(reopened.entries.map(\.command) == [command])
    }

    @Test("A extensão do Mural é consultada já na abertura")
    func ownExtensionIsQueriedOnStart() async throws {
        let identity = try await MuralExtensionGateTests.embeddedIdentity()
        let loads = OSAllocatedUnfairLock(initialState: [String]())
        let (catalog, _) = try makeCatalog(isOwn: true, loads: loads)
        catalog.start()
        await waitUntil("comandos da extensão do Mural", timeout: .seconds(20)) { !catalog.entries.isEmpty }
        #expect(loads.withLock { $0 }.contains(identity.id))
        #expect(catalog.entries.map(\.command) == [command])
    }

    @Test("Identidade que some do monitor sai dos menus e do cache")
    func removedIdentityLeavesListAndCache() async throws {
        let identity = try await MuralExtensionGateTests.embeddedIdentity()
        let loads = OSAllocatedUnfairLock(initialState: [String]())
        let (catalog, defaults) = try makeCatalog(isOwn: false, loads: loads)
        await catalog.update([identity])
        try await catalog.refresh(identity)
        #expect(catalog.entries.count == 1)

        await catalog.update([])
        #expect(catalog.entries.isEmpty)
        let reopened = MuralExtensionCatalog(defaults: defaults, isOwn: { _ in false }, load: { _ in [] })
        await reopened.update([identity])
        #expect(reopened.entries.isEmpty)
    }
}
