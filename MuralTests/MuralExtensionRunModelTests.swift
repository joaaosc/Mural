import ExtensionFoundation
import Foundation
import MuralExtensions
import MuralKit
import Testing
import os

@testable import Mural

@Suite("Execução de extensão na janela", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct MuralExtensionRunModelTests {
    /// Extensão falsa: guarda as ações recebidas e prende o primeiro lote até o teste soltar.
    actor FakeChannel: MuralExtensionChannel {
        private(set) var actions: [ExtensionRequest.Action] = []
        private(set) var closed = false
        private var blocked: CheckedContinuation<Void, Never>?

        func send(_ request: ExtensionRequest) async throws -> ExtensionResponse {
            actions.append(request.action)
            if request.action == .append { await withCheckedContinuation { blocked = $0 } }
            return ExtensionResponse(runID: request.runID)
        }

        func close() { closed = true }
        var isBlocked: Bool { blocked != nil }

        func releaseAppend() {
            blocked?.resume()
            blocked = nil
        }
    }

    private let command = ExtensionCommand(
        id: "contar", title: "Contar", symbol: "number", zones: [.menu], capabilities: [.board, .selection])

    private func makeModel(
        _ fixture: MuralExtensionCollectionTests.Fixture, channel: FakeChannel,
        connects: OSAllocatedUnfairLock<Int> = .init(initialState: 0)
    ) -> MuralExtensionRunModel {
        MuralExtensionRunModel(
            tabs: fixture.tabs, isAvailable: { _ in true }, isPaid: { _ in false },
            connect: { _ in
                connects.withLock { $0 += 1 }
                return channel
            })
    }

    @Test("Cancelar no meio encerra a execução, avisa a extensão com .cancel e libera a janela")
    func cancelMidRun() async throws {
        let fixture = try await MuralExtensionCollectionTests.makeFixture()
        _ = try #require(fixture.model.importText("mural mural nuvem", as: .text))
        let identity = try await MuralExtensionGateTests.embeddedIdentity()
        let channel = FakeChannel()
        let model = makeModel(fixture, channel: channel)
        let session = fixture.tabs.selected?.session
        #expect(model.start(.init(identity: identity, command: command, scope: .board, session: session)))
        await waitUntil("lote preso na extensão") { await channel.isBlocked }

        model.cancel()
        await channel.releaseAppend()
        await waitUntil("execução encerrada") { !model.running }
        await waitUntil("extensão avisada e conexão fechada") {
            let actions = await channel.actions
            let closed = await channel.closed
            return actions.contains(.cancel) && closed
        }
        #expect(await channel.actions == [.begin, .append, .cancel])
        #expect(!model.running)
        #expect(!model.hasUnsavedResult)
        await fixture.close()
    }

    @Test("Dois pedidos seguidos abrem uma execução só")
    func secondStartIsRefused() async throws {
        let fixture = try await MuralExtensionCollectionTests.makeFixture()
        _ = try #require(fixture.model.importText("mural", as: .text))
        let identity = try await MuralExtensionGateTests.embeddedIdentity()
        let channel = FakeChannel()
        let connects = OSAllocatedUnfairLock(initialState: 0)
        let model = makeModel(fixture, channel: channel, connects: connects)
        let authorization = MuralExtensionRunModel.Authorization(
            identity: identity, command: command, scope: .board, session: fixture.tabs.selected?.session)

        #expect(model.start(authorization))
        #expect(!model.start(authorization))
        await waitUntil("lote preso na extensão") { await channel.isBlocked }
        await channel.releaseAppend()
        await waitUntil("execução encerrada") { !model.running }
        #expect(connects.withLock { $0 } == 1)
        #expect(await channel.actions == [.begin, .append, .finish])
        await fixture.close()
    }
}
