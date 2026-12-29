import StoreKit
import SwiftUI

/// As linhas de quem ainda não tem um produto: o preço, "Restaurar compras" e a resposta de cada um. Vai dentro de uma `Section`.
struct PurchaseOffer: View {
    let product: StoreProduct
    let purchases: AppPurchases
    /// O começo dos identificadores de acessibilidade destas linhas.
    let id: String
    @State private var isVisible = false
    @State private var isUnavailable = false
    @State private var isRestoring = false
    @State private var notice: AppPurchases.Notice?

    var body: some View {
        if isUnavailable {
            LabeledContent {
                Button("Tentar de novo", action: retry)
                    .accessibilityIdentifier("\(id)-retry")
            } label: {
                switch product {
                case .supporter: Text("O apoio não está disponível agora.")
                case .mathPackage: Text("A extensão não está disponível agora.")
                }
            }
        } else if purchases.ownership(of: product) == .notOwned {
            // Preço, carregamento e confirmação são da Apple.
            ProductView(id: product.rawValue)
                .productViewStyle(.compact)
                // Sem produto, a view da Apple fica no esqueleto cinza para sempre.
                .storeProductTask(for: product.rawValue, action: productChanged)
                .onInAppPurchaseStart { _ in notice = nil }
                // A documentação diz que sem isto a compra chega por `Transaction.updates`. No ambiente de testes do
                // macOS 27.4 ela não chega, e a compra só apareceria ao reabrir o app.
                .onInAppPurchaseCompletion { _, result in await show(purchases.purchaseCompleted(product, result)) }
        }
        Button("Restaurar compras", action: restore)
            .disabled(isRestoring)
            .accessibilityIdentifier("\(id)-restore")
            .onAppear { isVisible = true }
            .task { await purchases.loadIfNeeded(product) }
            .onDisappear { isVisible = false }
        if let notice {
            Text(notice.message(for: product))
                .accessibilityIdentifier("\(id)-notice")
        }
    }

    private func productChanged(_ state: Product.TaskState) {
        switch state {
        case .unavailable, .failure: isUnavailable = true
        case .loading, .success: break
        @unknown default: break
        }
    }

    private func retry() {
        notice = nil
        isUnavailable = false
    }

    private func restore() {
        isRestoring = true
        notice = nil
        Task {
            show(await purchases.restore(product))
            isRestoring = false
        }
    }

    /// Escreve a resposta sob os botões e a fala ao VoiceOver, que não vê uma linha nova aparecer longe do foco.
    private func show(_ notice: AppPurchases.Notice?) {
        self.notice = notice
        if let notice, isVisible { AccessibilityNotification.Announcement(notice.message(for: product)).post() }
    }
}
