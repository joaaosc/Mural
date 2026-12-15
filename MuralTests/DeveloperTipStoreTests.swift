import Foundation
import StoreKit
import Synchronization
import Testing

@testable import Mural

@Suite("Apoio ao desenvolvedor (StoreKit)")
@MainActor
struct DeveloperTipStoreTests {
    private nonisolated static let sampleOffer = DeveloperTipOffer(
        id: DeveloperTipProduct.id,
        displayName: "Apoiar o Buvard",
        description: "Contribuição opcional para apoiar o desenvolvimento independente do Buvard.",
        displayPrice: "US$ 4,00")

    private nonisolated static let sampleLoaded = DeveloperTipLoadedProduct(offer: sampleOffer, storeProduct: nil)

    @Test("Carregar o produto expõe o preço vindo do StoreKit sem repetir buscas já prontas")
    func loadsOfferAndCachesLoadedState() async {
        let loads = Mutex(0)
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: {
                    loads.withLock { $0 += 1 }
                    return Self.sampleLoaded
                },
                purchase: { _, _ in .userCancelled }))

        await store.loadIfNeeded()
        #expect(store.state == .ready(Self.sampleOffer))
        #expect(store.offer?.displayPrice == "US$ 4,00")
        #expect(store.errorMessage == nil)

        await store.loadIfNeeded()
        #expect(loads.withLock { $0 } == 1)
    }

    @Test("Produto ausente ou erro de rede entra em indisponível e permite tentar novamente")
    func unavailableCanRetryAndRecover() async {
        let attempt = Mutex(0)
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: {
                    let current = attempt.withLock {
                        $0 += 1
                        return $0
                    }
                    if current == 1 { throw URLError(.notConnectedToInternet) }
                    if current == 2 { return nil }
                    return Self.sampleLoaded
                },
                purchase: { _, _ in .userCancelled }))

        await store.loadIfNeeded()
        #expect(store.state == .unavailable)

        await store.loadIfNeeded()
        #expect(store.state == .unavailable)

        await store.reload()
        #expect(store.state == .ready(Self.sampleOffer))
    }

    @Test("Compra verificada agradece e finaliza a transação consumível exatamente uma vez")
    func verifiedPurchaseThanksAndFinishes() async {
        let finishedCount = Mutex(0)
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: { Self.sampleLoaded },
                purchase: { _, _ in
                    .verified(transactionID: 101) {
                        finishedCount.withLock { $0 += 1 }
                    }
                }))

        await store.loadIfNeeded()
        await store.purchase()

        #expect(store.state == .thanked(Self.sampleOffer))
        #expect(store.errorMessage == nil)
        #expect(finishedCount.withLock { $0 } == 1)
    }

    @Test("Compra consumível agradecida permite contribuir novamente")
    func consumableCanBePurchasedAgainAfterThanks() async {
        let nextID = Mutex(UInt64(200))
        let finished = Mutex<[UInt64]>([])
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: { Self.sampleLoaded },
                purchase: { _, _ in
                    let id = nextID.withLock {
                        $0 += 1
                        return $0
                    }
                    return .verified(transactionID: id) {
                        finished.withLock { $0.append(id) }
                    }
                }))

        await store.loadIfNeeded()
        await store.purchase()
        await store.purchase()

        #expect(store.state == .thanked(Self.sampleOffer))
        #expect(finished.withLock { $0 } == [201, 202])
    }

    @Test("Transação não verificada não agradece e não finaliza")
    func unverifiedPurchaseShowsErrorWithoutThanking() async {
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: { Self.sampleLoaded },
                purchase: { _, _ in .unverified }))

        await store.loadIfNeeded()
        await store.purchase()

        #expect(store.state == .ready(Self.sampleOffer))
        #expect(store.errorMessage != nil)
    }

    @Test("Cancelamento pela pessoa volta silenciosamente para o estado pronto")
    func cancellationClearsBusyWithoutError() async {
        for cancelByError in [false, true] {
            let store = DeveloperTipStore(
                client: .init(
                    loadProduct: { Self.sampleLoaded },
                    purchase: { _, _ in
                        if cancelByError { throw StoreKitError.userCancelled }
                        return .userCancelled
                    }))

            await store.loadIfNeeded()
            await store.purchase()

            #expect(store.state == .ready(Self.sampleOffer))
            #expect(store.errorMessage == nil)
        }
    }

    @Test("Compra pendente aguarda aprovação e agradece quando chega verificada em Transaction.updates")
    func pendingPurchaseCompletesWhenUpdateArrives() async {
        let finishedCount = Mutex(0)
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: { Self.sampleLoaded },
                purchase: { _, _ in .pending }))

        await store.loadIfNeeded()
        await store.purchase()
        #expect(store.state == .pending(Self.sampleOffer))
        #expect(finishedCount.withLock { $0 } == 0)

        await store.process(
            DeveloperTipTransactionEvent(
                productID: DeveloperTipProduct.id,
                transactionID: 303,
                isVerified: true,
                isRevoked: false,
                finish: { finishedCount.withLock { $0 += 1 } }))

        #expect(store.state == .thanked(Self.sampleOffer))
        #expect(finishedCount.withLock { $0 } == 1)
    }

    @Test("Erro técnico do StoreKit não vaza na mensagem da interface")
    func technicalErrorUsesLocalizedFallback() async throws {
        let secretDetail = "RAW_STOREKIT_TECHNICAL_DETAIL_999"
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: { Self.sampleLoaded },
                purchase: { _, _ in
                    throw NSError(
                        domain: "SKErrorDomain", code: 2,
                        userInfo: [NSLocalizedDescriptionKey: secretDetail])
                }))

        await store.loadIfNeeded()
        await store.purchase()

        #expect(store.state == .ready(Self.sampleOffer))
        let message = try #require(store.errorMessage)
        #expect(!message.contains(secretDetail))
    }

    @Test("Atualização de outro produto ou não verificada é ignorada; transação revogada é finalizada sem agradecer")
    func transactionUpdatesFilterAndRespectRevocation() async {
        let finishedCount = Mutex(0)
        let store = DeveloperTipStore(
            client: .init(
                loadProduct: { Self.sampleLoaded },
                purchase: { _, _ in .userCancelled }))

        await store.loadIfNeeded()

        await store.process(
            DeveloperTipTransactionEvent(
                productID: "com.joaocosta.Mural.other",
                transactionID: 401,
                isVerified: true,
                isRevoked: false,
                finish: { finishedCount.withLock { $0 += 1 } }))
        #expect(store.state == .ready(Self.sampleOffer))
        #expect(finishedCount.withLock { $0 } == 0)

        await store.process(
            DeveloperTipTransactionEvent(
                productID: DeveloperTipProduct.id,
                transactionID: 402,
                isVerified: false,
                isRevoked: false,
                finish: { finishedCount.withLock { $0 += 1 } }))
        #expect(store.state == .ready(Self.sampleOffer))
        #expect(finishedCount.withLock { $0 } == 0)

        await store.process(
            DeveloperTipTransactionEvent(
                productID: DeveloperTipProduct.id,
                transactionID: 403,
                isVerified: true,
                isRevoked: true,
                finish: { finishedCount.withLock { $0 += 1 } }))
        #expect(store.state == .ready(Self.sampleOffer))
        #expect(finishedCount.withLock { $0 } == 1)
    }
}
