import Foundation
import OSLog
import Observation
import StoreKit

/// O que se compra no app. Uma extensão nova é um caso a mais aqui; todas são compras únicas.
enum StoreProduct: String, CaseIterable {
    case supporter = "com.joaocosta.Mural.supporter"
    case mathPackage = "com.joaocosta.Mural.mathpackage"

    /// Falso mantém a extensão fechada em Release, mesmo para quem tivesse a compra. Só o titular autoriza a venda.
    var isForSale: Bool {
        switch self {
        case .supporter: true
        case .mathPackage: false
        }
    }
}

/// As compras da pessoa: a única escuta da StoreKit no app, para todos os produtos.
///
/// Nada é gravado aqui: a fonte é a StoreKit, então a compra volta depois de reinstalar e some depois de um reembolso.
@MainActor @Observable
final class AppPurchases {
    static let shared = AppPurchases()
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Compras")

    enum Ownership {
        /// A StoreKit ainda não respondeu: não libera o recurso, mas também não oferece a compra a quem talvez já tenha pagado.
        case unknown
        case owned, notOwned
    }

    /// O que dizer depois de um clique em comprar ou restaurar quando a compra não apareceu.
    enum Notice {
        case nothingFound, unavailable, purchaseFailed, pending

        func message(for product: StoreProduct) -> String {
            switch self {
            case .nothingFound:
                String(
                    localized: "Nenhuma compra para restaurar nesta conta da App Store.",
                    comment: "Resposta ao botão Restaurar compras, nos Ajustes")
            case .unavailable:
                String(
                    localized: "Não foi possível consultar a App Store. Tente de novo mais tarde.",
                    comment: "Resposta ao botão Restaurar compras, nos Ajustes")
            case .purchaseFailed:
                String(
                    localized: "Não foi possível concluir a compra. Tente de novo mais tarde.",
                    comment: "Resposta à compra do apoio, nos Ajustes")
            case .pending:
                switch product {
                case .supporter:
                    String(
                        localized: "A compra aguarda aprovação. O selo aparece aqui quando ela for aprovada.",
                        comment: "Resposta à compra do apoio que depende de um responsável, nos Ajustes")
                case .mathPackage:
                    String(
                        localized: "A compra aguarda aprovação. A extensão é liberada quando ela for aprovada.",
                        comment: "Resposta à compra de uma extensão que depende de um responsável, nos Ajustes")
                }
            }
        }
    }

    private var ownership: [StoreProduct: Ownership] = [:]
    /// Os estornos que a App Store entregou (id da transação e quando foi assinado): a lista de direitos ainda mostra a compra estornada por
    /// perto de 1 s. Uma compra nova tem outro id, e um estorno desfeito vem assinado depois.
    @ObservationIgnored private var revoked: [UInt64: Date] = [:]
    /// A compra que acabou de chegar também demora perto de 1 s para entrar na lista: até lá, uma leitura vazia não a desfaz.
    @ObservationIgnored private var justBought: [StoreProduct: (id: UInt64, at: ContinuousClock.Instant)] = [:]
    /// Rechecagem agendada quando a janela de tolerância termina, para o estado não ficar preso em `.owned`.
    @ObservationIgnored private var listingChecks: [StoreProduct: Task<Void, Never>] = [:]
    private let listingDelay: Duration

    init(listingDelay: Duration = .seconds(10)) {
        self.listingDelay = listingDelay
    }

    isolated deinit {
        for task in listingChecks.values { task.cancel() }
    }

    func ownership(of product: StoreProduct) -> Ownership { ownership[product] ?? .unknown }

    func owns(_ product: StoreProduct) -> Bool { ownership(of: product) == .owned }

    /// Corre enquanto o app estiver aberto. A escuta vem primeiro, como a Apple pede: uma compra aprovada ou reembolsada com o app
    /// fechado só é entregue uma vez, logo depois da abertura.
    func observe() async {
        let updates = Transaction.updates
        async let current: Void = refresh()
        for await update in updates { await apply(update) }
        await current
    }

    /// O resultado do botão de compra da Apple. `nil` quando não há o que dizer (a compra apareceu ou a pessoa cancelou).
    func purchaseCompleted(_ product: StoreProduct, _ result: Result<Product.PurchaseResult, any Error>) async -> Notice? {
        switch result {
        case .success(.success(let transaction)):
            await apply(transaction)
            return owns(product) ? nil : .purchaseFailed
        case .success(.pending):
            return .pending
        case .success(.userCancelled), .failure(StoreKitError.userCancelled):
            return nil
        case .success:
            return .purchaseFailed
        case .failure(let error):
            Self.logger.error("Compra não concluída: \(String(describing: error), privacy: .private)")
            return .purchaseFailed
        }
    }

    /// Só no clique: a App Store pede a senha. Ela traz as compras da conta inteira; a resposta é sobre o produto do botão clicado.
    /// `nil` quando não há o que dizer (a compra apareceu ou a pessoa desistiu da senha).
    func restore(_ product: StoreProduct) async -> Notice? {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return nil
        } catch {
            Self.logger.error("Restauração indisponível: \(String(describing: error), privacy: .private)")
            return .unavailable
        }
        justBought[product] = nil
        listingChecks.removeValue(forKey: product)?.cancel()
        await refresh()
        return owns(product) ? nil : .nothingFound
    }

    /// Pergunta de novo à StoreKit, que responde do que está guardado no Mac, sem rede nem senha. É aqui que a compra some quando a conta
    /// da App Store troca: a StoreKit não avisa.
    func refresh() async {
        for product in StoreProduct.allCases { await refresh(product) }
    }

    /// Para uma tela que abriu antes da leitura feita ao abrir o app.
    func loadIfNeeded(_ product: StoreProduct) async {
        if ownership(of: product) == .unknown { await refresh(product) }
    }

    private func refresh(_ product: StoreProduct) async {
        var found: [Transaction] = []
        for await case .verified(let transaction) in Transaction.currentEntitlements(for: product.rawValue) {
            found.append(transaction)
        }
        if found.isEmpty, case .verified(let transaction) = await Transaction.latest(for: product.rawValue) { found.append(transaction) }
        // Decide só depois de ler tudo: um estorno ou uma compra pode ter chegado durante a leitura.
        let owned = found.filter(isOwned)
        let remaining = justBought[product].map { listingDelay - $0.at.duration(to: .now) }
        let hasJustBought = remaining.map { $0 > .zero } ?? false
        ownership[product] = !owned.isEmpty || hasJustBought ? .owned : .notOwned
        if !owned.isEmpty || !hasJustBought {
            listingChecks.removeValue(forKey: product)?.cancel()
            if !hasJustBought { justBought[product] = nil }
        } else if let remaining, listingChecks[product] == nil {
            listingChecks[product] = Task { [weak self] in
                do {
                    try await Task.sleep(for: remaining)
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                self.listingChecks[product] = nil
                await self.refresh(product)
            }
        }
        for transaction in owned { await transaction.finish() }
    }

    func apply(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else {
            Self.logger.error("Transação recusada pela verificação da StoreKit")
            return
        }
        // Transação de um produto desconhecido fica sem `finish()`: quem a entregar é que a encerra.
        guard let product = StoreProduct(rawValue: transaction.productID) else { return }
        if transaction.revocationDate != nil {
            revoked[transaction.id] = max(transaction.signedDate, revoked[transaction.id] ?? .distantPast)
            // O estorno de outra transação (uma compra antiga, a cópia da família) não derruba a que acabou de chegar.
            if justBought[product]?.id == transaction.id {
                justBought[product] = nil
                listingChecks.removeValue(forKey: product)?.cancel()
            }
            await refresh(product)
        } else if isOwned(transaction) {
            listingChecks.removeValue(forKey: product)?.cancel()
            justBought[product] = (transaction.id, .now)
            ownership[product] = .owned
        }
        await transaction.finish()
    }

    private func isOwned(_ transaction: Transaction) -> Bool {
        guard Self.accepts(bundleID: transaction.appBundleID, environment: transaction.environment), transaction.revocationDate == nil
        else {
            return false
        }
        // Assinadas no mesmo instante, a do estorno vence.
        return revoked[transaction.id].map { transaction.signedDate > $0 } ?? true
    }

    /// Só a compra deste app, feita na App Store ou no TestFlight; a loja simulada do Xcode vale apenas em Debug.
    static func accepts(bundleID: String, environment: AppStore.Environment) -> Bool {
        guard bundleID == "com.joaocosta.Mural" else { return false }
        #if DEBUG
        if environment == .xcode { return true }
        #endif
        return environment == .production || environment == .sandbox
    }
}
