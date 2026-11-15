import StoreKit
import SwiftUI

/// Compra da Nuvem de Palavras: preço vindo da loja, nova tentativa quando o produto não carrega e "Restaurar compras" sempre
/// à vista, mesmo antes de escolher a extensão.
struct WordCloudPurchaseSection: View {
    let purchase: WordCloudPurchase
    @State private var error: String?

    var body: some View {
        Section("Nuvem de Palavras") {
            Text("Conta as palavras da seleção, do mural ou de todos os murais e guarda a nuvem como imagem e nota no mural.")
                .foregroundStyle(.secondary)
            if purchase.unlocked {
                Label("Comprada", systemImage: "checkmark.seal")
                    .accessibilityIdentifier("extensions-purchase-status")
            } else if let product = purchase.product {
                Button("Comprar por \(product.displayPrice)", systemImage: "cart", action: buy)
                    .accessibilityIdentifier("extensions-purchase-buy")
            } else {
                LabeledContent("Preço", value: purchase.productError ?? "Carregando…")
                Button("Tentar de novo", systemImage: "arrow.clockwise", action: retry)
                    .accessibilityIdentifier("extensions-purchase-retry")
            }
            Button("Restaurar compras", systemImage: "arrow.uturn.backward", action: restore)
                .accessibilityIdentifier("extensions-purchase-restore")
            if let notice = purchase.notice {
                Text(notice).foregroundStyle(.secondary).accessibilityIdentifier("extensions-purchase-notice")
            }
            if let error {
                Text(error).foregroundStyle(.red).textSelection(.enabled)
                    .accessibilityIdentifier("extensions-purchase-error")
            }
        }
    }

    private func buy() {
        Task {
            do { try await purchase.purchase() } catch { self.error = error.localizedDescription }
        }
    }

    private func retry() {
        Task { await purchase.loadProduct() }
    }

    private func restore() {
        Task {
            do { try await purchase.restore() } catch { self.error = error.localizedDescription }
        }
    }
}
