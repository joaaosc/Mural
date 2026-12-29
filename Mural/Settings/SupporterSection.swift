import StoreKit
import SwiftUI

/// O apoio nos Ajustes: a compra única, ou o selo de quem já apoia. Não libera recurso nenhum.
struct SupporterSection: View {
    let purchases: AppPurchases
    /// Falso quando o Tempo de Uso ou um perfil de gerenciamento proíbem compras: não se oferece o que não dá para pagar.
    /// Relido quando os Ajustes voltam à frente: a restrição pode ter mudado nos Ajustes do Sistema.
    private var canPay: Bool {
        _ = appearsActive
        return AppStore.canMakePayments
    }
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        if purchases.owns(.supporter) || canPay {
            Section {
                if purchases.owns(.supporter) {
                    Label {
                        Text("Você apoia o Buvard. Obrigado!")
                    } icon: {
                        Image(systemName: "heart.fill").foregroundStyle(.pink)
                    }
                    .accessibilityIdentifier("settings-supporter-badge")
                } else {
                    PurchaseOffer(product: .supporter, purchases: purchases, id: "settings-supporter")
                }
            } footer: {
                Text("O apoio é opcional e não libera recursos.")
                    .accessibilityIdentifier("settings-supporter-footer")
            }
        }
    }
}
