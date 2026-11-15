import Foundation
import MuralExtensions
import Testing
import os

@testable import Mural

@Suite("Prazo da resposta da extensão")
struct MuralExtensionReplyTests {
    @Test("A resposta que chega cancela a tarefa de prazo")
    func responseCancelsDeadline() {
        let pending = PendingReply {}
        pending.startDeadline(after: .seconds(30))
        #expect(pending.isDeadlinePending)
        pending.resolve(.success(ExtensionResponse()))
        #expect(!pending.isDeadlinePending)
    }

    @Test("Resposta resolvida antes de o prazo começar não deixa tarefa dormindo")
    func resolvedBeforeDeadline() {
        let pending = PendingReply {}
        pending.resolve(.failure(CancellationError()))
        pending.startDeadline(after: .seconds(30))
        #expect(!pending.isDeadlinePending)
    }

    @Test("Prazo esgotado resolve a resposta e avisa uma vez só")
    func deadlineExpires() async {
        let expirations = OSAllocatedUnfairLock(initialState: 0)
        let pending = PendingReply { expirations.withLock { $0 += 1 } }
        pending.startDeadline(after: .milliseconds(10))
        await waitUntil("prazo esgotar") { expirations.withLock { $0 } == 1 }
        pending.expire()
        #expect(expirations.withLock { $0 } == 1)
        #expect(!pending.isDeadlinePending)
    }
}
