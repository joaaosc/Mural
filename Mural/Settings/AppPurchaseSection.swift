import Foundation
import SwiftUI

struct AppPurchaseSection: View {
    var verification: AppPurchaseVerification = .shared

    var body: some View {
        Section {
            Text(verification.isChecking ? String(localized: "Verificando a compra…") : verification.status.message)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("settings-app-purchase-status")
            Button("Verificar Compra na App Store…", action: refresh)
                .disabled(verification.isChecking)
                .accessibilityIdentifier("settings-app-purchase-refresh")
        } header: {
            Text("App Store")
        } footer: {
            Text("A verificação pode pedir autenticação na App Store. Seus murais continuam disponíveis se ela estiver indisponível.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refresh() {
        Task { await verification.check(refresh: true) }
    }
}
