import Foundation
import StoreKit
import StoreKitTest
import Testing

@testable import Mural

/// Existe um só ambiente de testes da StoreKit: tudo o que mexe nele fica nesta suíte, em fila (suítes diferentes correm juntas).
@Suite("Compra do apoio no ambiente de testes", .serialized)
@MainActor
final class SupporterPurchaseTests {
    let session: SKTestSession
    private static let otherID = "com.joaocosta.Mural.teste.outro"

    init() throws {
        let url = try #require(Bundle(for: Self.self).url(forResource: "Buvard", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
    }

    deinit {
        session.resetToDefaultState()
        session.clearTransactions()
    }

    @Test("A compra simulada aparece para o app como direito verificado")
    func purchaseReachesEntitlements() async throws {
        let product = try #require(try await Product.products(for: [SupporterStatus.productID]).first)
        #expect(product.type == .nonConsumable)
        let bought = try await buyAndWaitForEntitlement()
        #expect(bought.productID == SupporterStatus.productID)
        #expect(bought.environment == .xcode)
    }

    @Test("A compra feita com o app aberto mostra o apoio e é encerrada")
    func purchaseWhileObserving() async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        #expect(!status.isSupporter)
        try await session.buyProduct(identifier: SupporterStatus.productID)
        await waitUntil("o apoio aparecer") { status.isSupporter }
        await waitUntil("a transação ser encerrada") { await self.unfinished().isEmpty }
    }

    @Test("Ao reabrir o app, uma compra já encerrada volta sem nenhum aviso novo")
    func reopening() async throws {
        let bought = try await buyAndWaitForEntitlement()
        await bought.finish()
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        await waitUntil("o apoio voltar") { status.isSupporter }
    }

    @Test("O reembolso tira o apoio, e uma leitura atrasada da compra antiga não o devolve")
    func refund() async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        let bought = try await session.buyProduct(identifier: SupporterStatus.productID)
        await waitUntil("o apoio aparecer") { status.isSupporter }
        let stale = try await latest(SupporterStatus.productID)

        try session.refundTransaction(identifier: UInt(bought.id))
        await waitUntil("o apoio sair") { !status.isSupporter }
        await status.apply(stale)
        #expect(!status.isSupporter)
    }

    @Test("Conta da App Store trocada: a compra some da loja, e a pergunta seguinte tira o apoio; restaurar diz que não achou nada")
    func accountChange() async throws {
        try await buyAndWaitForEntitlement()
        let status = SupporterStatus()
        await status.refresh()
        #expect(status.isSupporter)
        session.clearTransactions()
        await waitUntil("a compra sair da loja") { await Transaction.latest(for: SupporterStatus.productID) == nil }
        #expect(await status.restore() == .nothingFound)
        #expect(!status.isSupporter)
    }

    @Test("Comprar de novo depois de um reembolso devolve o apoio")
    func buyingAgainAfterRefund() async throws {
        let status = SupporterStatus()
        let first = try await buyAndWaitForEntitlement()
        try session.refundTransaction(identifier: UInt(first.id))
        await waitUntil("o reembolso aparecer") {
            guard case .verified(let transaction)? = await Transaction.latest(for: SupporterStatus.productID) else { return false }
            return transaction.revocationDate != nil
        }
        await status.apply(try await latest(SupporterStatus.productID))
        #expect(!status.isSupporter)
        let second = try await session.buyProduct(identifier: SupporterStatus.productID)
        await status.apply(.verified(second))
        #expect(second.id != first.id && status.isSupporter)
    }

    @Test("Só vale a compra deste app, da App Store, do TestFlight ou, em Debug, da loja simulada")
    func acceptedOrigins() {
        let app = "com.joaocosta.Mural"
        for environment in [AppStore.Environment.production, .sandbox, .xcode] {
            #expect(SupporterStatus.accepts(bundleID: app, environment: environment))
            #expect(!SupporterStatus.accepts(bundleID: "com.exemplo.Outro", environment: environment))
        }
        #expect(!SupporterStatus.accepts(bundleID: app, environment: .init(rawValue: "Desconhecido")))
    }

    @Test("A compra que depende de aprovação só vale depois de aprovada")
    func askToBuy() async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        session.askToBuyEnabled = true
        let product = try #require(try await Product.products(for: [SupporterStatus.productID]).first)
        #expect(await status.purchaseCompleted(.success(try await product.purchase())) == .pending)
        #expect(!status.isSupporter)
        let pending = try #require(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: pending.identifier)
        await waitUntil("o apoio aparecer") { status.isSupporter }
    }

    @Test("A resposta à compra: silêncio para quem compra ou cancela, aviso para quem não conseguiu")
    func purchaseAnswers() async throws {
        let status = SupporterStatus()
        #expect(await status.purchaseCompleted(.success(.userCancelled)) == nil)
        #expect(await status.purchaseCompleted(.failure(StoreKitError.userCancelled)) == nil)
        #expect(await status.purchaseCompleted(.failure(StoreKitError.unknown)) == .purchaseFailed)
        #expect(!status.isSupporter)

        let product = try #require(try await Product.products(for: [SupporterStatus.productID]).first)
        #expect(await status.purchaseCompleted(.success(try await product.purchase())) == nil)
        #expect(status.isSupporter)
    }

    @Test("Outro produto não vale como apoio nem é encerrado por esta classe")
    func otherProduct() async throws {
        let status = SupporterStatus()
        let other = try await session.buyProduct(identifier: Self.otherID)
        await status.apply(try await latest(other.productID))
        #expect(!status.isSupporter)
        #expect(await unfinished() == [Self.otherID])
    }

    @Test("Transação que não passa na verificação não vale como apoio")
    func unverified() async throws {
        try await session.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
        try await session.buyProduct(identifier: SupporterStatus.productID)
        let status = SupporterStatus()
        let forged = try await latest(SupporterStatus.productID)
        #expect(await status.purchaseCompleted(.success(.success(forged))) == .purchaseFailed)
        #expect(!status.isSupporter)
    }

    @Test("Sem rede o apoio continua, inclusive ao reabrir e depois de uma restauração que falhou")
    func offline() async throws {
        try await buyAndWaitForEntitlement()
        let offline = StoreKitError.networkError(URLError(.notConnectedToInternet))
        try await session.setSimulatedError(.generic(offline), forAPI: .loadProducts)
        try await session.setSimulatedError(.generic(offline), forAPI: .appStoreSync)
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        await waitUntil("o apoio voltar") { status.isSupporter }
        #expect(await status.restore() == .unavailable)
        #expect(status.isSupporter)
    }

    @Test("Restaurar acha a compra, avisa quando não há nenhuma e cala quando a pessoa desiste da senha")
    func restore() async throws {
        let status = SupporterStatus()
        #expect(await status.restore() == .nothingFound)
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .appStoreSync)
        #expect(await status.restore() == nil)
        #expect(!status.isSupporter)

        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        try await buyAndWaitForEntitlement()
        #expect(await status.restore() == nil)
        #expect(status.isSupporter)
    }

    /// Um estado novo já escutando, como o app faz ao abrir. O respiro é da StoreKit, que não avisa quando a escuta está ligada:
    /// medido, um aviso que cai nos primeiros 50 ms se perde (9 de 12), e a partir de 100 ms chegaram 48 de 48.
    func observing() async throws -> (SupporterStatus, Task<Void, Never>) {
        let status = SupporterStatus()
        let observer = Task { await status.observe() }
        try await Task.sleep(for: .milliseconds(300))
        return (status, observer)
    }

    /// Compra datada de um mês atrás: a lista de direitos usa o relógio da StoreKit, que atrasa o tempo em que o Mac dormiu, e uma compra
    /// de agora ficaria "no futuro", fora da lista, por esse tempo todo.
    @discardableResult
    private func buyAndWaitForEntitlement() async throws -> Transaction {
        try await session.buyProduct(identifier: SupporterStatus.productID, options: [.purchaseDate(.now - 30 * 86_400)])
        var owned: Transaction?
        await waitUntil("a compra virar direito") {
            for await case .verified(let transaction) in Transaction.currentEntitlements(for: SupporterStatus.productID) {
                owned = transaction
            }
            return owned != nil
        }
        return try #require(owned)
    }

    /// `Transaction.latest` também pode levar um instante para ver a compra que `buyProduct` acabou de devolver.
    private func latest(_ id: String) async throws -> VerificationResult<Transaction> {
        var found: VerificationResult<Transaction>?
        await waitUntil("a transação aparecer") {
            found = await Transaction.latest(for: id)
            return found != nil
        }
        return try #require(found)
    }

    private func unfinished() async -> [String] {
        var ids: [String] = []
        for await item in Transaction.unfinished { ids.append(item.unsafePayloadValue.productID) }
        return ids
    }
}
