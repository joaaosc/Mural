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
    /// A lista de direitos demora perto de 1 s para acompanhar uma compra ou um reembolso: a transação assinada por último vence.
    @ObservationIgnored private var lastSigned = Date.distantPast

    /// Corre enquanto o app estiver aberto. A escuta vem primeiro, como a Apple pede: uma compra aprovada ou reembolsada com o app
    /// fechado só é entregue uma vez, logo depois da abertura.
    func observe() async {
        let updates = Transaction.updates
        async let current: Void = readEntitlements()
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
        await readEntitlements()
        return isSupporter ? nil : .nothingFound
    }

    private func readEntitlements() async {
        for await entitlement in Transaction.currentEntitlements(for: Self.productID) { await apply(entitlement) }
    }

    func apply(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else {
            Self.logger.error("Transação recusada pela verificação da StoreKit")
            return
        }
        // Transação de outro produto fica sem `finish()`: quem a entregar é que a encerra.
        guard transaction.productID == Self.productID else { return }
        // Assinadas no mesmo instante, a do reembolso vence, seja qual for a ordem de chegada.
        let isRevoked = transaction.revocationDate != nil
        if transaction.signedDate > lastSigned || (transaction.signedDate == lastSigned && isRevoked) {
            lastSigned = transaction.signedDate
            isSupporter = !isRevoked
        }
        await transaction.finish()
    }
}
