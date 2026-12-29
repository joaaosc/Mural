import StoreKit
import SwiftUI

/// A aba Extensões dos Ajustes: o que se compra no app. Uma janela, e não um menu, porque a folha de compra da Apple precisa de uma que
/// não feche no meio.
struct ExtensionsSettingsView: View {
    var purchases: AppPurchases = .shared
    /// Relida quando os Ajustes voltam à frente, como em `SupporterSection`.
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        Form {
            // Enquanto não houver compra, quem não tem a extensão também não a vê: a App Store recusa oferta que não dá para comprar.
            if NumberKitAccess.isUnlocked { MathPackageSection() }
            SupporterSection(purchases: purchases)
            if !purchases.owns(.supporter), !canPay {
                Section { Text("As compras no app estão desativadas neste Mac.").foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }

    private var canPay: Bool {
        _ = appearsActive
        return AppStore.canMakePayments
    }
}

#if DEBUG
#Preview("Extensões", traits: .fixedLayout(width: 500, height: 570)) {
    ExtensionsSettingsView()
}
#endif
