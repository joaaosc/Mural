import Foundation
import OSLog
import Observation
import StoreKit

/// Se a pessoa fez a compra única de apoio. Só o selo dos Ajustes lê isto: nenhum recurso depende do apoio.
///
/// Nada é gravado aqui: a fonte é a StoreKit, então o selo volta depois de reinstalar e some depois de um reembolso.
@MainActor @Observable
final class SupporterStatus {
    static let shared = SupporterStatus()
    static let productID = "com.joaocosta.Mural.supporter"
    private static let logger = Logger(subsystem: "com.joaocosta.Mural", category: "Apoio")

    /// O que dizer depois de um clique em comprar ou restaurar quando o selo não apareceu.
    enum Notice {
        case nothingFound, unavailable, purchaseFailed, pending

        var message: String {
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
                String(
                    localized: "A compra aguarda aprovação. O selo aparece aqui quando ela for aprovada.",
                    comment: "Resposta à compra do apoio que depende de um responsável, nos Ajustes")
            }
        }
    }

    private(set) var isSupporter = false
    /// Os estornos que a App Store entregou (id da transação e quando foi assinado): a lista de direitos ainda mostra a compra estornada por
    /// perto de 1 s. Uma compra nova tem outro id, e um estorno desfeito vem assinado depois.
    @ObservationIgnored private var revoked: [UInt64: Date] = [:]
    /// A compra que acabou de chegar também demora perto de 1 s para entrar na lista: até lá, uma leitura vazia não a desfaz.
    @ObservationIgnored private var purchasedAt: ContinuousClock.Instant?
    private static let listingDelay = Duration.seconds(10)

    /// Corre enquanto o app estiver aberto. A escuta vem primeiro, como a Apple pede: uma compra aprovada ou reembolsada com o app
    /// fechado só é entregue uma vez, logo depois da abertura.
    func observe() async {
        let updates = Transaction.updates
        async let current: Void = refresh()
        for await update in updates { await apply(update) }
        await current
    }

    /// O resultado do botão de compra da Apple. `nil` quando não há o que dizer (o selo apareceu ou a pessoa cancelou).
    func purchaseCompleted(_ result: Result<Product.PurchaseResult, any Error>) async -> Notice? {
        switch result {
        case .success(.success(let transaction)):
            await apply(transaction)
            return isSupporter ? nil : .purchaseFailed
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

    /// Só no clique: a App Store pede a senha. `nil` quando não há o que dizer (o selo apareceu ou a pessoa desistiu da senha).
    func restore() async -> Notice? {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            return nil
        } catch {
            Self.logger.error("Restauração indisponível: \(String(describing: error), privacy: .private)")
            return .unavailable
        }
        purchasedAt = nil
        await refresh()
        return isSupporter ? nil : .nothingFound
    }

    /// Pergunta de novo à StoreKit, que responde do que está guardado no Mac, sem rede nem senha. É aqui que o selo some quando a conta da
    /// App Store troca: a StoreKit não avisa.
    func refresh() async {
        var found: [Transaction] = []
        for await case .verified(let transaction) in Transaction.currentEntitlements(for: Self.productID) { found.append(transaction) }
        if found.isEmpty, case .verified(let transaction) = await Transaction.latest(for: Self.productID) { found.append(transaction) }
        // Decide só depois de ler tudo: um estorno ou uma compra pode ter chegado durante a leitura.
        let owned = found.filter(isOwned)
        isSupporter = !owned.isEmpty || purchasedAt.map { $0.duration(to: .now) < Self.listingDelay } ?? false
        for transaction in owned { await transaction.finish() }
    }

    func apply(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else {
            Self.logger.error("Transação recusada pela verificação da StoreKit")
            return
        }
        // Transação de outro produto fica sem `finish()`: quem a entregar é que a encerra.
        guard transaction.productID == Self.productID else { return }
        if transaction.revocationDate != nil {
            revoked[transaction.id] = max(transaction.signedDate, revoked[transaction.id] ?? .distantPast)
            purchasedAt = nil
            await refresh()
        } else if isOwned(transaction) {
            purchasedAt = .now
            isSupporter = true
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
