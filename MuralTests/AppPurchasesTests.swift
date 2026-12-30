import Foundation
import StoreKit
import StoreKitTest
import Testing

@testable import Mural

/// Existe um só ambiente de testes da StoreKit: tudo o que mexe nele fica nesta suíte, em fila (suítes diferentes correm juntas).
@Suite("Compra do apoio no ambiente de testes", .serialized)
@MainActor
final class AppPurchasesTests {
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
        let product = try #require(try await Product.products(for: [StoreProduct.supporter.rawValue]).first)
        #expect(product.type == .nonConsumable)
        let bought = try await buyAndWaitForEntitlement()
        #expect(bought.productID == StoreProduct.supporter.rawValue)
        #expect(bought.environment == .xcode)
    }

    @Test("A compra feita com o app aberto mostra o apoio e é encerrada")
    func purchaseWhileObserving() async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        #expect(!status.owns(.supporter))
        try await session.buyProduct(identifier: StoreProduct.supporter.rawValue)
        await waitUntil("o apoio aparecer") { status.owns(.supporter) }
        await waitUntil("a transação ser encerrada") { await self.unfinished().isEmpty }
    }

    @Test("Ao reabrir o app, uma compra já encerrada volta sem nenhum aviso novo")
    func reopening() async throws {
        let bought = try await buyAndWaitForEntitlement()
        await bought.finish()
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        await waitUntil("o apoio voltar") { status.owns(.supporter) }
    }

    @Test("O reembolso tira o apoio, e uma leitura atrasada da compra antiga não o devolve")
    func refund() async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        let bought = try await session.buyProduct(identifier: StoreProduct.supporter.rawValue)
        await waitUntil("o apoio aparecer") { status.owns(.supporter) }
        let stale = try await latest(StoreProduct.supporter.rawValue)

        try session.refundTransaction(identifier: UInt(bought.id))
        await waitUntil("o apoio sair") { !status.owns(.supporter) }
        await status.apply(stale)
        #expect(!status.owns(.supporter))
    }

    @Test("Conta da App Store trocada: a compra some da loja, e a pergunta seguinte tira o apoio; restaurar diz que não achou nada")
    func accountChange() async throws {
        try await buyAndWaitForEntitlement()
        let status = AppPurchases()
        await status.refresh()
        #expect(status.owns(.supporter))
        session.clearTransactions()
        await waitUntil("a compra sair da loja") { await Transaction.latest(for: StoreProduct.supporter.rawValue) == nil }
        #expect(await status.restore(.supporter) == .nothingFound)
        #expect(!status.owns(.supporter))
    }

    @Test("Conta trocada logo depois da compra: passada a folga da lista de direitos, o apoio sai sozinho")
    func accountChangeRightAfterBuying() async throws {
        let status = AppPurchases(listingDelay: .seconds(2))
        let bought = try await buyAndWaitForEntitlement()
        session.clearTransactions()
        await waitUntil("a compra sair da loja") { await Transaction.latest(for: StoreProduct.supporter.rawValue) == nil }
        await status.apply(.verified(bought))
        await status.refresh()
        #expect(status.owns(.supporter))
        await waitUntil("o apoio sair") { !status.owns(.supporter) }
    }

    @Test("Antes de a loja responder o estado é “ainda não sei”; depois da resposta, cada produto tem o seu")
    func unknownUntilAnswered() async {
        let status = AppPurchases()
        for product in StoreProduct.allCases { #expect(status.ownership(of: product) == .unknown) }
        await status.loadIfNeeded(.supporter)
        #expect(status.ownership(of: .supporter) == .notOwned)
        #expect(status.ownership(of: .mathPackage) == .unknown)
        await status.refresh()
        #expect(status.ownership(of: .mathPackage) == .notOwned)
    }

    @Test("Uma compra não mexe na outra: comprar, restaurar e reembolsar valem só para o próprio produto")
    func productsAreIndependent() async throws {
        let status = AppPurchases()
        try await buyAndWaitForEntitlement()
        let package = try await buyAndWaitForEntitlement(.mathPackage)
        await status.refresh()
        #expect(status.owns(.supporter) && status.owns(.mathPackage))

        try session.refundTransaction(identifier: UInt(package.id))
        await waitUntil("o reembolso aparecer") {
            guard case .verified(let transaction)? = await Transaction.latest(for: package.productID) else { return false }
            return transaction.revocationDate != nil
        }
        await status.apply(try await latest(package.productID))
        #expect(status.owns(.supporter) && status.ownership(of: .mathPackage) == .notOwned)
        #expect(await status.restore(.mathPackage) == .nothingFound)
        #expect(await status.restore(.supporter) == nil)
    }

    @Test("Comprar de novo depois de um reembolso devolve o apoio")
    func buyingAgainAfterRefund() async throws {
        let status = AppPurchases()
        let first = try await buyAndWaitForEntitlement()
        try session.refundTransaction(identifier: UInt(first.id))
        await waitUntil("o reembolso aparecer") {
            guard case .verified(let transaction)? = await Transaction.latest(for: StoreProduct.supporter.rawValue) else { return false }
            return transaction.revocationDate != nil
        }
        let refunded = try await latest(StoreProduct.supporter.rawValue)
        await status.apply(refunded)
        #expect(!status.owns(.supporter))
        let second = try await session.buyProduct(identifier: StoreProduct.supporter.rawValue)
        await status.apply(.verified(second))
        #expect(second.id != first.id && status.owns(.supporter))
        // O aviso do estorno antigo entregue de novo não desfaz a compra nova, que ainda nem entrou na lista de direitos. Estornar a
        // segunda sem contar ao estado é o jeito de ter a lista vazia.
        try session.refundTransaction(identifier: UInt(second.id))
        await waitUntil("a lista esvaziar") {
            guard case .verified(let last)? = await Transaction.latest(for: second.productID), last.id == second.id else { return false }
            for await _ in Transaction.currentEntitlements(for: second.productID) { return false }
            return last.revocationDate != nil
        }
        await status.apply(.verified(second))
        await status.apply(refunded)
        #expect(status.owns(.supporter))
    }

    @Test("Fim da janela de tolerância reconsulta a StoreKit e retira o direito se a compra não entrou na lista")
    func listingDelayRevalidatesAutomatically() async throws {
        let status = AppPurchases(listingDelay: .milliseconds(120))
        let bought = try await session.buyProduct(identifier: StoreProduct.supporter.rawValue)
        try session.refundTransaction(identifier: UInt(bought.id))
        await waitUntil("a lista esvaziar") {
            guard case .verified(let last)? = await Transaction.latest(for: bought.productID), last.id == bought.id else { return false }
            for await _ in Transaction.currentEntitlements(for: bought.productID) { return false }
            return last.revocationDate != nil
        }
        await status.apply(.verified(bought))
        await status.refresh()
        #expect(status.owns(.supporter))
        await waitUntil("o direito sair após a janela de tolerância") { !status.owns(.supporter) }
        #expect(status.ownership(of: .supporter) == .notOwned)
    }

    @Test("Só vale a compra deste app, da App Store, do TestFlight ou, em Debug, da loja simulada")
    func acceptedOrigins() {
        let app = "com.joaocosta.Mural"
        for environment in [AppStore.Environment.production, .sandbox, .xcode] {
            #expect(AppPurchases.accepts(bundleID: app, environment: environment))
            #expect(!AppPurchases.accepts(bundleID: "com.exemplo.Outro", environment: environment))
        }
        #expect(!AppPurchases.accepts(bundleID: app, environment: .init(rawValue: "Desconhecido")))
    }

    @Test("A compra que depende de aprovação só vale depois de aprovada")
    func askToBuy() async throws {
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        session.askToBuyEnabled = true
        let product = try #require(try await Product.products(for: [StoreProduct.supporter.rawValue]).first)
        #expect(await status.purchaseCompleted(.supporter, .success(try await product.purchase())) == .pending)
        #expect(!status.owns(.supporter))
        let pending = try #require(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: pending.identifier)
        await waitUntil("o apoio aparecer") { status.owns(.supporter) }
    }

    @Test("A resposta à compra: silêncio para quem compra ou cancela, aviso para quem não conseguiu")
    func purchaseAnswers() async throws {
        let status = AppPurchases()
        #expect(await status.purchaseCompleted(.supporter, .success(.userCancelled)) == nil)
        #expect(await status.purchaseCompleted(.supporter, .failure(StoreKitError.userCancelled)) == nil)
        #expect(await status.purchaseCompleted(.supporter, .failure(StoreKitError.unknown)) == .purchaseFailed)
        #expect(!status.owns(.supporter))

        let product = try #require(try await Product.products(for: [StoreProduct.supporter.rawValue]).first)
        #expect(await status.purchaseCompleted(.supporter, .success(try await product.purchase())) == nil)
        #expect(status.owns(.supporter))
    }

    @Test("Outro produto não vale como apoio nem é encerrado por esta classe")
    func otherProduct() async throws {
        let status = AppPurchases()
        let other = try await session.buyProduct(identifier: Self.otherID)
        await status.apply(try await latest(other.productID))
        #expect(!status.owns(.supporter))
        #expect(await unfinished() == [Self.otherID])
    }

    @Test("Transação que não passa na verificação não vale como apoio")
    func unverified() async throws {
        try await session.setSimulatedError(.verification(.invalidSignature), forAPI: .verification)
        try await session.buyProduct(identifier: StoreProduct.supporter.rawValue)
        let status = AppPurchases()
        let forged = try await latest(StoreProduct.supporter.rawValue)
        #expect(await status.purchaseCompleted(.supporter, .success(.success(forged))) == .purchaseFailed)
        #expect(!status.owns(.supporter))
    }

    @Test("Sem rede o apoio continua, inclusive ao reabrir e depois de uma restauração que falhou")
    func offline() async throws {
        try await buyAndWaitForEntitlement()
        let offline = StoreKitError.networkError(URLError(.notConnectedToInternet))
        try await session.setSimulatedError(.generic(offline), forAPI: .loadProducts)
        try await session.setSimulatedError(.generic(offline), forAPI: .appStoreSync)
        let (status, observer) = try await observing()
        defer { observer.cancel() }
        await waitUntil("o apoio voltar") { status.owns(.supporter) }
        #expect(await status.restore(.supporter) == .unavailable)
        #expect(status.owns(.supporter))
    }

    @Test("Restaurar acha a compra, avisa quando não há nenhuma e cala quando a pessoa desiste da senha")
    func restore() async throws {
        let status = AppPurchases()
        #expect(await status.restore(.supporter) == .nothingFound)
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .appStoreSync)
        #expect(await status.restore(.supporter) == nil)
        #expect(!status.owns(.supporter))

        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        try await buyAndWaitForEntitlement()
        #expect(await status.restore(.supporter) == nil)
        #expect(status.owns(.supporter))
    }

    /// Um estado novo já escutando, como o app faz ao abrir. O respiro é da StoreKit, que não avisa quando a escuta está ligada:
    /// medido, um aviso que cai nos primeiros 50 ms se perde (9 de 12), e a partir de 100 ms chegaram 48 de 48.
    func observing() async throws -> (AppPurchases, Task<Void, Never>) {
        let status = AppPurchases()
        let observer = Task { await status.observe() }
        try await Task.sleep(for: .milliseconds(300))
        return (status, observer)
    }

    /// Compra datada de um mês atrás: a lista de direitos usa o relógio da StoreKit, que atrasa o tempo em que o Mac dormiu, e uma compra
    /// de agora ficaria "no futuro", fora da lista, por esse tempo todo.
    @discardableResult
    private func buyAndWaitForEntitlement(_ product: StoreProduct = .supporter) async throws -> Transaction {
        try await session.buyProduct(identifier: product.rawValue, options: [.purchaseDate(.now - 30 * 86_400)])
        var owned: Transaction?
        await waitUntil("a compra virar direito") {
            for await case .verified(let transaction) in Transaction.currentEntitlements(for: product.rawValue) {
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
