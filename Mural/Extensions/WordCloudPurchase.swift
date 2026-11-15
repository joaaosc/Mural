import Observation
import StoreKit

@MainActor
@Observable
final class WordCloudPurchase {
    static let shared = WordCloudPurchase()
    static let productID = "com.joaocosta.Mural.wordcloud"
    private(set) var unlocked = false
    private(set) var product: Product?
    private var generation = 0
    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                guard !Task.isCancelled else { break }
                if case .verified(let transaction) = result, transaction.productID == Self.productID {
                    await transaction.finish()
                    await self?.refresh()
                }
            }
        }
    }

    isolated deinit { updates?.cancel() }

    func refresh() async {
        generation += 1
        let currentGeneration = generation
        var entitled = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
                transaction.productID == Self.productID,
                transaction.revocationDate == nil
            {
                entitled = true
            }
        }
        guard generation == currentGeneration else { return }
        unlocked = entitled
    }

    func loadProduct() async throws {
        product = try await Product.products(for: [Self.productID]).first
    }

    func purchase() async throws {
        guard let product else { return }
        switch try await product.purchase() {
        case .success(.verified(let transaction)):
            await transaction.finish()
            await refresh()
        case .success(.unverified):
            throw Failure.unverified
        case .pending, .userCancelled:
            break
        @unknown default:
            break
        }
    }

    func restore() async throws {
        try await AppStore.sync()
        await refresh()
    }

    enum Failure: LocalizedError {
        case unverified
        var errorDescription: String? { "Não foi possível verificar a compra." }
    }
}
