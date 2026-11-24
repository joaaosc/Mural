import Foundation
import StoreKit
import Testing

@testable import Mural

@MainActor
struct AppPurchaseVerificationTests {
    private let nonce = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
    private let device = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
    // Vetor SHA-384 independente: UTF-8 do nonce seguido do id, ambos em minúsculas.
    private let digest = Data([
        0xd0, 0xe3, 0x37, 0xc2, 0xda, 0xb0, 0xef, 0x7d, 0xc7, 0x20, 0xea, 0x3d, 0xda, 0xd1, 0xe9, 0x10,
        0xa3, 0xf0, 0xb8, 0x6e, 0x32, 0x58, 0xe3, 0x1d, 0x3e, 0x16, 0xfc, 0xd0, 0x06, 0x22, 0x7a, 0x91,
        0xb1, 0xf5, 0x98, 0xa3, 0xa9, 0xe7, 0x07, 0x62, 0x93, 0x10, 0x2d, 0x19, 0x61, 0xc2, 0x20, 0x8f,
    ])

    @Test("A prova deve corresponder ao app e ao dispositivo; revogação não autoriza compra")
    func validatesIdentityDeviceAndRevocation() {
        #expect(evaluate() == .verified)
        #expect(evaluate(bundleID: "com.example.other") == .unverified)
        #expect(evaluate(deviceID: nil) == .unavailable)
        #expect(evaluate(deviceID: UUID()) == .unverified)
        #expect(evaluate(nonce: UUID()) == .unverified)
        #expect(evaluate(proof: Data()) == .unverified)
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
        let verification = AppPurchaseVerification { _ in
            requests += 1
            return await withCheckedContinuation { continuation = $0 }
        }
        let first = Task { await verification.check() }
        while continuation == nil { await Task.yield() }
        await verification.check(refresh: true)
        #expect(requests == 1)
        #expect(verification.isChecking)
        continuation?.resume(returning: .verified)
        await first.value
        #expect(verification.status == .verified)
        #expect(!verification.isChecking)
    }

    @Test("Erro de rede não é tratado como prova inválida")
    func reportsUnavailable() async {
        let verification = AppPurchaseVerification { _ in throw URLError(.notConnectedToInternet) }
        await verification.check()
        #expect(verification.status == .unavailable)
        #expect(!verification.isChecking)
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

    private func evaluate(
        bundleID: String = "com.joaocosta.Mural", environment: AppStore.Environment = .production,
        revocationDate: Date? = nil, nonce: UUID? = nil, deviceID: UUID? = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"),
        proof: Data? = nil
    ) -> AppPurchaseVerification.Status {
        AppPurchaseVerification.evaluate(
            bundleID: bundleID, environment: environment, revocationDate: revocationDate,
            nonce: nonce ?? self.nonce, deviceID: deviceID, deviceVerification: proof ?? digest)
    }
}
