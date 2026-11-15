import Foundation
import StoreKit
import StoreKitTest
import Testing

@testable import Mural

private final class BundleToken {}

/// Loja simulada pelo arquivo `WordCloudPurchases.storekit` do pacote de testes, sem diálogos.
@Suite("Compra da Nuvem de Palavras", .serialized, .timeLimit(.minutes(2)))
@MainActor
struct WordCloudPurchaseTests {
    private func makeStore() async throws -> SKTestSession {
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "WordCloudPurchases", withExtension: "storekit"))
        let store = try SKTestSession(contentsOf: url)
        // A loja local guarda os ajustes entre sessões (pedir aprovação, erro simulado): cada teste parte do estado neutro.
        // `resetToDefaultState()` não serve: ele também tira o app do ambiente local e a busca do produto vai à loja de verdade.
        store.clearTransactions()
        store.askToBuyEnabled = false
        store.disableDialogs = true
        try await store.setSimulatedError(nil, forAPI: .purchase)
        return store
    }

    private func purchased(_ store: SKTestSession) throws -> SKTestTransaction {
        try #require(store.allTransactions().first { $0.productIdentifier == WordCloudPurchase.productID })
    }

    @Test(
        "Comprar libera a Nuvem de Palavras",
        .disabled(
            "A loja local deste macOS (27.3) não aplica os ajustes do SKTestSession: o agente da StoreKit registra \"no such column: octane_overrides.invitation_management\" e a compra fica adiada (estado 4) mesmo com askToBuyEnabled = false."
        ))
    func purchaseUnlocks() async throws {
        let store = try await makeStore()
        let purchase = WordCloudPurchase()
        await purchase.loadProduct()
        _ = try #require(purchase.product, "\(purchase.productError ?? "sem erro")")
        #expect(purchase.unlocked)
        store.clearTransactions()
    }

    @Test(
        "Reembolso bloqueia de novo sem reabrir o app",
        .disabled(
            "A loja local deste macOS (27.3) não aplica os ajustes do SKTestSession: o agente da StoreKit registra \"no such column: octane_overrides.invitation_management\" e a compra fica adiada (estado 4) mesmo com askToBuyEnabled = false."
        ))
    func refundLocksAgain() async throws {
        let store = try await makeStore()
        let purchase = WordCloudPurchase()
        await purchase.loadProduct()
        try await purchase.purchase()
        #expect(purchase.unlocked)
        try store.refundTransaction(identifier: purchased(store).identifier)
        await waitUntil("reembolso chegar pelas atualizações de transação", timeout: .seconds(20)) { !purchase.unlocked }
        store.clearTransactions()
    }

    @Test(
        "Restaurar compras libera uma compra feita antes",
        .disabled(
            "A loja local deste macOS (27.3) não aplica os ajustes do SKTestSession: o agente da StoreKit registra \"no such column: octane_overrides.invitation_management\" e a compra fica adiada (estado 4) mesmo com askToBuyEnabled = false."
        ))
    func restoreUnlocks() async throws {
        let store = try await makeStore()
        _ = try await store.buyProduct(identifier: WordCloudPurchase.productID)
        let purchase = WordCloudPurchase()
        try await purchase.restore()
        #expect(purchase.unlocked)
        store.clearTransactions()
    }

    @Test("Compra pendente de aprovação não libera e mostra o aviso")
    func askToBuyDoesNotUnlock() async throws {
        let store = try await makeStore()
        store.askToBuyEnabled = true
        let purchase = WordCloudPurchase()
        await purchase.loadProduct()
        try await purchase.purchase()
        #expect(!purchase.unlocked)
        #expect(purchase.notice != nil)
        store.clearTransactions()
    }

    @Test("Transação que falha devolve erro e não libera")
    func failedTransaction() async throws {
        let store = try await makeStore()
        try await store.setSimulatedError(.generic(.unknown), forAPI: .purchase)
        let purchase = WordCloudPurchase()
        await purchase.loadProduct()
        await #expect(throws: (any Error).self) { try await purchase.purchase() }
        #expect(!purchase.unlocked)
        try await store.setSimulatedError(nil, forAPI: .purchase)
        store.clearTransactions()
    }
}
