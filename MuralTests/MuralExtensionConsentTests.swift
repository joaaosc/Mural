import ExtensionFoundation
import Foundation
import MuralExtensions
import MuralKit
import Testing
import os

@testable import Mural

@Suite("Consentimento das extensões", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct MuralExtensionConsentTests {
    private let command = ExtensionCommand(
        id: "contar", title: "Contar", symbol: "number", zones: [.menu], capabilities: [.selection])

    @Test("Extensão de terceiro: nome, identificador, aviso de que não é do Mural, tipos de texto e a seleção de N cartões")
    func thirdPartySelection() {
        let message = MuralExtensionRunModel.consentMessage(
            extensionName: "Resumos", bundleIdentifier: "com.exemplo.Resumos", isOwn: false, scope: .selection,
            selectionCount: 2, boardTitle: "Viagem", libraryCount: 0)
        #expect(message.contains("Resumos"))
        #expect(message.contains("com.exemplo.Resumos"))
        #expect(message.contains("não foi feita pelo Mural"))
        #expect(message.contains("a seleção de 2 cartões"))
        #expect(message.contains("legendas"))
    }

    @Test("Mural atual e todos os murais dizem de onde sai o texto")
    func boardAndLibrary() {
        let board = MuralExtensionRunModel.consentMessage(
            extensionName: "Nuvem de Palavras", bundleIdentifier: "com.joaocosta.Mural.WordCloudExtension", isOwn: true,
            scope: .board, selectionCount: 0, boardTitle: "Viagem", libraryCount: 0)
        #expect(board.contains("o mural “Viagem”"))
        #expect(board.contains("textos livres"))
        #expect(!board.contains("não foi feita pelo Mural"))
        let library = MuralExtensionRunModel.consentMessage(
            extensionName: "Resumos", bundleIdentifier: "com.exemplo.Resumos", isOwn: false, scope: .library,
            selectionCount: 0, boardTitle: nil, libraryCount: 3)
        #expect(library.contains("todos os 3 murais"))
    }

    @Test("A coleta usa a seleção congelada, mesmo que a seleção mude depois do clique")
    func collectionUsesFrozenSelection() async throws {
        let fixture = try await MuralExtensionCollectionTests.makeFixture()
        let authorized = try #require(fixture.model.importText("Autorizado", as: .text))
        let other = try #require(fixture.model.importText("Outro", as: .text))
        let session = try #require(fixture.tabs.selected?.session)
        session.select([other.id])
        let collected = OSAllocatedUnfairLock(initialState: [String]())

        _ = try await fixture.context.collect(
            scope: .selection, selected: [authorized.id], consume: { texts in collected.withLock { $0 += texts } },
            progress: { _, _ in })

        let texts = collected.withLock { $0 }
        #expect(texts.contains("Autorizado"))
        #expect(!texts.contains("Outro"))
        await fixture.close()
    }

    @Test("O consentimento guarda a seleção do clique e diz quantos cartões saem")
    func authorizationFreezesSelection() async throws {
        let fixture = try await MuralExtensionCollectionTests.makeFixture()
        let authorized = try #require(fixture.model.importText("Autorizado", as: .text))
        let other = try #require(fixture.model.importText("Outro", as: .text))
        let session = try #require(fixture.tabs.selected?.session)
        let model = MuralExtensionRunModel(
            tabs: fixture.tabs, isAvailable: { _ in true }, isPaid: { _ in false },
            connect: { _ in throw CancellationError() })
        model.selected = try await MuralExtensionGateTests.embeddedIdentity()
        model.scope = .selection
        session.select([authorized.id])

        await model.requestAuthorization(command)
        session.select([other.id])

        #expect(model.authorization?.selectedIDs == [authorized.id])
        #expect(model.authorization?.message.contains("a seleção de 1 cartão") == true)
        await fixture.close()
    }
}
