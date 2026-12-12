import Foundation
import StoreKit
import Testing

@testable import Mural

@MainActor
struct AppPurchaseVerificationTests {
    @Test("O identificador do app decide; a revogação não autoriza compra")
    func validatesIdentityAndRevocation() {
        #expect(evaluate() == .verified)
        #expect(evaluate(bundleID: "com.example.other") == .unverified)
        #expect(evaluate(revocationDate: Date()) == .revoked)
    }

    @Test("Uma prova de sandbox nunca se apresenta como compra de produção")
    func distinguishesTestEnvironments() {
        #expect(evaluate(environment: .sandbox) == .testing)
        #if DEBUG
        #expect(evaluate(environment: .xcode) == .testing)
        #else
        #expect(evaluate(environment: .xcode) == .unverified)
        #endif
    }

    @Test("Só a compra não validada ou revogada pede atenção nos Ajustes")
    func needsAttentionOnlyForProblems() {
        typealias Status = AppPurchaseVerification.Status
        let problems = [Status.unverified, .revoked]
        let fine = [Status.notChecked, .verified, .testing, .unavailable]
        #expect(problems.allSatisfy { $0.needsAttention })
        #expect(!fine.contains { $0.needsAttention })
    }

    @Test("A consulta automática não pede atualização autenticada; a ação explícita pede")
    func refreshRequiresExplicitRequest() async {
        var requests: [Bool] = []
        let verification = AppPurchaseVerification { refresh in
            requests.append(refresh)
            return .verified
        }
        await verification.check()
        await verification.check(refresh: true)
        #expect(requests == [false, true])
        #expect(verification.status == .verified)
        #expect(!verification.isChecking)
    }

    @Test("Consultas simultâneas não abrem autenticações concorrentes")
    func coalescesConcurrentChecks() async {
        var continuation: CheckedContinuation<AppPurchaseVerification.Status, Never>?
        var requests = 0
        let verification = AppPurchaseVerification { refresh in
            requests += 1
            if refresh { return .verified }
            return await withCheckedContinuation { continuation = $0 }
        }
        let first = Task { await verification.check() }
        while continuation == nil { await Task.yield() }
        await verification.check(refresh: true)
        #expect(requests == 1)
        #expect(verification.isChecking)
        continuation?.resume(returning: .verified)
        await first.value
        #expect(requests == 2)
        #expect(verification.status == .verified)
        #expect(!verification.isChecking)
    }

    @Test("A falta de rede não apaga uma verificação já concluída")
    func offlineAfterVerification() async {
        let verification = AppPurchaseVerification { refresh in
            if refresh { throw URLError(.notConnectedToInternet) }
            return .verified
        }
        await verification.check()
        await verification.check(refresh: true)
        #expect(verification.status == .verified)
    }

    @Test("Erro de rede não é tratado como prova inválida")
    func reportsUnavailable() async {
        let verification = AppPurchaseVerification { _ in throw URLError(.notConnectedToInternet) }
        await verification.check()
        #expect(verification.status == .unavailable)
        #expect(!verification.isChecking)
    }

    @Test("A seção de compra fica à mostra depois de uma consulta sem rede que sucede uma não validada")
    func attentionSticksAfterOfflineCheck() async {
        var results: [Result<AppPurchaseVerification.Status, URLError>] = [
            .success(.unverified), .failure(URLError(.notConnectedToInternet)),
        ]
        let verification = AppPurchaseVerification { _ in try results.removeFirst().get() }
        await verification.check()
        await verification.check()
        #expect(verification.status == .unavailable)
        #expect(verification.hasNeededAttention)
    }

    @Test("Cancelamento mantém o resultado anterior; falha de verificação o substitui")
    func preservesStatusOnlyOnCancellation() async {
        var calls = 0
        let verification = AppPurchaseVerification { _ in
            calls += 1
            if calls == 1 { return .verified }
            if calls == 2 { throw CancellationError() }
            return .unverified
        }
        await verification.check()
        await verification.check(refresh: true)
        #expect(verification.status == .verified)
        await verification.check()
        #expect(verification.status == .unverified)
        #expect(!verification.isChecking)
    }

    @Test("Cancelar o pedido de senha da App Store mantém o estado anterior")
    func keepsStatusWhenTheUserCancelsAuthentication() async {
        var calls = 0
        let verification = AppPurchaseVerification { _ in
            calls += 1
            if calls == 1 { return .unverified }
            throw StoreKitError.userCancelled
        }
        await verification.check()
        await verification.check(refresh: true)
        #expect(verification.status == .unverified)
        #expect(!verification.isChecking)
    }

    private func evaluate(
        bundleID: String = "com.joaocosta.Mural", environment: AppStore.Environment = .production, revocationDate: Date? = nil
    ) -> AppPurchaseVerification.Status {
        AppPurchaseVerification.evaluate(bundleID: bundleID, environment: environment, revocationDate: revocationDate)
    }
}
