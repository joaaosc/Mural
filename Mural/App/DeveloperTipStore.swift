import Foundation
import OSLog
import Observation
import StoreKit

/// Identificador do produto consumível de apoio voluntário ao desenvolvedor na Mac App Store.
nonisolated enum DeveloperTipProduct {
    static let id = "com.joaocosta.Mural.tip.developer"
}

/// Metadados localizados do produto de apoio carregados do StoreKit (o preço sempre vem da App Store).
nonisolated struct DeveloperTipOffer: Equatable, Sendable {
    let id: String
    let displayName: String
    let description: String
    let displayPrice: String
}

/// Resultado interno da tentativa de compra, mantendo a finalização da transação separada para ocorrer após o registro local.
nonisolated enum DeveloperTipPurchaseOutcome: Sendable {
    case verified(transactionID: UInt64, finish: @Sendable () async -> Void)
    case unverified
    case userCancelled
    case pending
}

/// Evento de transação entregue pelo StoreKit (`Transaction.unfinished` ou `Transaction.updates`).
nonisolated struct DeveloperTipTransactionEvent: Sendable {
    let productID: String
    let transactionID: UInt64
    let isVerified: Bool
    let isRevoked: Bool
    let finish: @Sendable () async -> Void
}

/// Produto carregado do StoreKit (em testes unitários `storeProduct` é `nil`).
nonisolated struct DeveloperTipLoadedProduct: Sendable {
    let offer: DeveloperTipOffer
    let storeProduct: Product?
}

/// Gerencia o apoio opcional ao desenvolvedor via StoreKit 2 (compra consumível de US$ 4,00 ou equivalente local).
///
/// A observação de `Transaction.updates` e `Transaction.unfinished` começa na inicialização do app (`MuralApp.init`) para
/// concluir aprovações tardias (Pedir para Comprar), compras de outros dispositivos ou transações interrompidas. O apoio é
/// voluntário e não bloqueia nem libera recursos do Buvard.
@MainActor @Observable
final class DeveloperTipStore {
    static let shared = DeveloperTipStore()
    private nonisolated static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Apoio")

    /// Contrato de acesso ao StoreKit; permite injetar respostas determinísticas em testes unitários.
    nonisolated struct Client: Sendable {
        typealias SwiftUIPurchase = @MainActor (Product) async throws -> Product.PurchaseResult

        var loadProduct: @Sendable () async throws -> DeveloperTipLoadedProduct?
        var purchase: @Sendable (DeveloperTipLoadedProduct, SwiftUIPurchase?) async throws -> DeveloperTipPurchaseOutcome
    }

    enum State: Equatable {
        case idle
        case loading
        case ready(DeveloperTipOffer)
        case purchasing(DeveloperTipOffer)
        case pending(DeveloperTipOffer)
        case thanked(DeveloperTipOffer?)
        case unavailable
    }

    private(set) var state: State = .idle
    private(set) var errorMessage: String?

    @ObservationIgnored private let client: Client
    @ObservationIgnored private var loadedProduct: DeveloperTipLoadedProduct?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?
    @ObservationIgnored private var completedTransactionIDs: Set<UInt64> = []

    var isBusy: Bool {
        switch state {
        case .loading, .purchasing: true
        case .idle, .ready, .pending, .thanked, .unavailable: false
        }
    }

    var offer: DeveloperTipOffer? {
        switch state {
        case .ready(let offer), .purchasing(let offer), .pending(let offer): offer
        case .thanked(let offer): offer
        case .idle, .loading, .unavailable: nil
        }
    }

    init(client: Client = DeveloperTipStore.liveClient) {
        self.client = client
    }

    isolated deinit {
        updatesTask?.cancel()
    }

    /// Inicia a escuta vitalícia de transações inacabadas e atualizações do StoreKit. Idempotente.
    func startListening() {
        guard updatesTask == nil else { return }
        updatesTask = Task(priority: .utility) { [weak self] in
            for await verification in Transaction.unfinished {
                guard !Task.isCancelled else { return }
                await self?.process(Self.makeTransactionEvent(from: verification))
            }
            for await verification in Transaction.updates {
                guard !Task.isCancelled else { return }
                await self?.process(Self.makeTransactionEvent(from: verification))
            }
        }
    }

    /// Carrega o produto da App Store sob demanda (ao abrir a seção dos Ajustes ou a folha da barra lateral).
    func loadIfNeeded() async {
        switch state {
        case .idle, .unavailable:
            await reload()
        case .loading, .ready, .purchasing, .pending, .thanked:
            break
        }
    }

    /// Recarrega o produto da App Store, limpando erros anteriores.
    func reload() async {
        guard !isBusy else { return }
        let wasThanked = isThanked
        errorMessage = nil
        state = .loading
        do {
            let loaded = try await client.loadProduct()
            try Task.checkCancellation()
            guard let loaded else {
                loadedProduct = nil
                state = wasThanked ? .thanked(nil) : .unavailable
                return
            }
            loadedProduct = loaded
            state = wasThanked ? .thanked(loaded.offer) : .ready(loaded.offer)
        } catch is CancellationError {
            state = wasThanked ? .thanked(loadedProduct?.offer) : (loadedProduct.map { .ready($0.offer) } ?? .idle)
        } catch {
            let nsError = error as NSError
            Self.logger.error(
                "Produto de apoio indisponível (\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)): \(String(describing: error), privacy: .private)"
            )
            loadedProduct = nil
            state = wasThanked ? .thanked(nil) : .unavailable
        }
    }

    /// Inicia a compra consumível usando preferencialmente `PurchaseAction` do ambiente SwiftUI.
    func purchase(using swiftUIPurchase: Client.SwiftUIPurchase? = nil) async {
        guard !isBusy, let loaded = loadedProduct else { return }
        let previousState = state
        errorMessage = nil
        state = .purchasing(loaded.offer)
        do {
            let outcome = try await client.purchase(loaded, swiftUIPurchase)
            try Task.checkCancellation()
            switch outcome {
            case .verified(let transactionID, let finish):
                completedTransactionIDs.insert(transactionID)
                state = .thanked(loaded.offer)
                await finish()
            case .unverified:
                errorMessage = String(
                    localized: "Não foi possível confirmar a transação com a App Store.",
                    comment: "Erro quando a assinatura de uma contribuição do StoreKit não passa na verificação.")
                state = restoreReadyState(from: previousState, offer: loaded.offer)
            case .userCancelled:
                state = restoreReadyState(from: previousState, offer: loaded.offer)
            case .pending:
                state = .pending(loaded.offer)
            }
        } catch is CancellationError {
            state = restoreReadyState(from: previousState, offer: loaded.offer)
        } catch StoreKitError.userCancelled {
            state = restoreReadyState(from: previousState, offer: loaded.offer)
        } catch {
            let nsError = error as NSError
            Self.logger.error(
                "Falha na contribuição (\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)): \(String(describing: error), privacy: .private)"
            )
            errorMessage = String(
                localized: "Não foi possível concluir a contribuição agora. Confira sua conexão e tente novamente.",
                comment: "Mensagem de erro genérica quando a compra voluntária no StoreKit falha.")
            state = restoreReadyState(from: previousState, offer: loaded.offer)
        }
    }

    /// Processa um evento vindo de `Transaction.unfinished` ou `Transaction.updates`.
    func process(_ event: DeveloperTipTransactionEvent) async {
        guard event.productID == DeveloperTipProduct.id else { return }
        guard event.isVerified else {
            Self.logger.error("Transação de apoio não verificada ignorada.")
            return
        }
        if event.isRevoked {
            completedTransactionIDs.remove(event.transactionID)
            if case .thanked(let offer) = state, completedTransactionIDs.isEmpty {
                state = offer.map { .ready($0) } ?? (loadedProduct.map { .ready($0.offer) } ?? .idle)
            }
            await event.finish()
            return
        }
        let isNew = completedTransactionIDs.insert(event.transactionID).inserted
        if isNew {
            errorMessage = nil
            state = .thanked(loadedProduct?.offer ?? offer)
        }
        await event.finish()
    }

    private var isThanked: Bool {
        if case .thanked = state { return true }
        return false
    }

    private func restoreReadyState(from previous: State, offer: DeveloperTipOffer) -> State {
        if case .thanked = previous { return .thanked(offer) }
        return .ready(offer)
    }

    // MARK: Cliente real do StoreKit 2

    private nonisolated static var liveClient: Client {
        Client(
            loadProduct: {
                #if DEBUG
                if await LaunchConfiguration.isUITesting {
                    return DeveloperTipLoadedProduct(
                        offer: DeveloperTipOffer(
                            id: DeveloperTipProduct.id,
                            displayName: "Apoiar o Buvard",
                            description: "Contribuição opcional ao desenvolvedor.",
                            displayPrice: "US$ 4,00"),
                        storeProduct: nil)
                }
                #endif
                let products = try await Product.products(for: [DeveloperTipProduct.id])
                guard let product = products.first(where: { $0.id == DeveloperTipProduct.id }) else { return nil }
                return DeveloperTipLoadedProduct(
                    offer: DeveloperTipOffer(
                        id: product.id,
                        displayName: product.displayName,
                        description: product.description,
                        displayPrice: product.displayPrice),
                    storeProduct: product)
            },
            purchase: { loaded, swiftUIPurchase in
                guard let product = loaded.storeProduct else { return .userCancelled }
                let result: Product.PurchaseResult
                if let swiftUIPurchase {
                    result = try await swiftUIPurchase(product)
                } else {
                    result = try await product.purchase()
                }
                switch result {
                case .success(let verification):
                    switch verification {
                    case .verified(let transaction):
                        guard transaction.productID == DeveloperTipProduct.id, transaction.revocationDate == nil else {
                            await transaction.finish()
                            return .unverified
                        }
                        return .verified(transactionID: transaction.id, finish: { await transaction.finish() })
                    case .unverified(_, let error):
                        let nsError = error as NSError
                        Self.logger.error(
                            "Verificação da contribuição falhou (\(nsError.domain, privacy: .public) \(nsError.code, privacy: .public)): \(String(describing: error), privacy: .private)"
                        )
                        return .unverified
                    }
                case .userCancelled:
                    return .userCancelled
                case .pending:
                    return .pending
                @unknown default:
                    return .userCancelled
                }
            })
    }

    private nonisolated static func makeTransactionEvent(
        from verification: VerificationResult<Transaction>
    ) -> DeveloperTipTransactionEvent {
        switch verification {
        case .verified(let transaction):
            return DeveloperTipTransactionEvent(
                productID: transaction.productID,
                transactionID: transaction.id,
                isVerified: true,
                isRevoked: transaction.revocationDate != nil,
                finish: { await transaction.finish() })
        case .unverified(let transaction, _):
            return DeveloperTipTransactionEvent(
                productID: transaction.productID,
                transactionID: transaction.id,
                isVerified: false,
                isRevoked: false,
                finish: {})
        }
    }
}
