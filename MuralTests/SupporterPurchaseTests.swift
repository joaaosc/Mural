import Foundation
import StoreKit
import StoreKitTest
import Testing

@testable import Mural

/// Existe um só ambiente de testes da StoreKit por processo: os testes que mexem nele rodam em fila.
@Suite("Compra do apoio no ambiente de testes", .serialized)
@MainActor
struct SupporterPurchaseTests {
    private static let supporterID = "com.joaocosta.Mural.supporter"

    @Test("A compra simulada aparece para o app como direito verificado")
    func purchaseReachesEntitlements() async throws {
        let session = try Self.session()
        defer { session.clearTransactions() }

        let product = try #require(try await Product.products(for: [Self.supporterID]).first)
        #expect(product.type == .nonConsumable)

        let bought = try await session.buyProduct(identifier: Self.supporterID)
        #expect(bought.productID == Self.supporterID)

        // A lista de direitos demora perto de 1 s para mostrar a compra, mesmo com a transação já entregue: espera-se a condição.
        var owned: Transaction?
        await waitUntil("a compra virar direito", timeout: .seconds(5)) {
            for await case .verified(let transaction) in Transaction.currentEntitlements(for: Self.supporterID) {
                owned = transaction
            }
            return owned != nil
        }
        #expect(owned?.productID == Self.supporterID)
        #expect(owned?.environment == .xcode)
    }

    private static func session() throws -> SKTestSession {
        let url = try #require(Bundle(for: BundleToken.self).url(forResource: "Buvard", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        return session
    }

    private final class BundleToken {}
}
