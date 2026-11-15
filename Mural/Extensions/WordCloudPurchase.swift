import Observation
import StoreKit

@MainActor
@Observable
final class WordCloudPurchase {
    static let shared = WordCloudPurchase()
    static let productID = "com.joaocosta.Mural.wordcloud"
    private(set) var unlocked = false
    private(set) var product: Product?
    private(set) var productError: String?
    private(set) var notice: String?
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

    /// Falha de rede ou da loja não é definitiva: a seção da compra tenta de novo ao abrir e tem um botão para isso.
    func loadProduct() async {
        do {
            product = try await Product.products(for: [Self.productID]).first
            productError = product == nil ? "A Nuvem de Palavras não está disponível na loja agora." : nil
        } catch {
            productError = error.localizedDescription
        }
    }

    func purchase() async throws {
        guard let product else { return }
        notice = nil
        switch try await product.purchase() {
        case .success(.verified(let transaction)):
            await transaction.finish()
            await refresh()
        case .success(.unverified):
            throw Failure.unverified
        case .pending:
            // Pedido de aprovação a um responsável (Compartilhamento Familiar): libera sozinho quando aprovado, pelas atualizações.
            notice = "A compra aguarda a aprovação de um responsável. A Nuvem de Palavras é liberada assim que ela for aprovada."
        case .userCancelled:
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
