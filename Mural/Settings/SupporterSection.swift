import StoreKit
import SwiftUI

/// O apoio nos Ajustes: a compra única, ou o selo de quem já apoia. Não libera recurso nenhum.
struct SupporterSection: View {
    let status: SupporterStatus
    /// Falso quando o Tempo de Uso ou um perfil de gerenciamento proíbem compras: não se oferece o que não dá para pagar.
    /// Relido quando os Ajustes voltam à frente: a restrição pode ter mudado nos Ajustes do Sistema.
    private var canPay: Bool {
        _ = appearsActive
        return AppStore.canMakePayments
    }
    @Environment(\.appearsActive) private var appearsActive
    @State private var isVisible = false
    @State private var isUnavailable = false
    @State private var isRestoring = false
    @State private var notice: SupporterStatus.Notice?

    var body: some View {
        if status.isSupporter || canPay {
            Section {
                if status.isSupporter {
                    Label {
                        Text("Você apoia o Buvard. Obrigado!")
                    } icon: {
                        Image(systemName: "heart.fill").foregroundStyle(.pink)
                    }
                    .accessibilityIdentifier("settings-supporter-badge")
                } else {
                    if isUnavailable {
                        LabeledContent("O apoio não está disponível agora.") {
                            Button("Tentar de novo") {
                                notice = nil
                                isUnavailable = false
                            }
                            .accessibilityIdentifier("settings-supporter-retry")
                        }
                    } else {
                        // Preço, carregamento e confirmação são da Apple.
                        ProductView(id: SupporterStatus.productID)
                            .productViewStyle(.compact)
                            // Sem produto, a view da Apple fica no esqueleto cinza para sempre.
                            .storeProductTask(for: SupporterStatus.productID, action: productChanged)
                            .onInAppPurchaseStart { _ in notice = nil }
                            // A documentação diz que sem isto a compra chega por `Transaction.updates`. No ambiente de testes do
                            // macOS 27.4 ela não chega, e o selo só apareceria ao reabrir o app.
                            .onInAppPurchaseCompletion { _, result in await show(status.purchaseCompleted(result)) }
                    }
                    Button("Restaurar compras", action: restore)
                        .disabled(isRestoring)
                        .accessibilityIdentifier("settings-supporter-restore")
                    if let notice {
                        Text(notice.message)
                            .accessibilityIdentifier("settings-supporter-notice")
                    }
                }
            } footer: {
                Text("O apoio é opcional e não libera recursos.")
                    .accessibilityIdentifier("settings-supporter-footer")
                    // No rodapé porque ele existe com e sem o selo.
                    .onChange(of: status.isSupporter) { notice = nil }
                    .onAppear { isVisible = true }
                    .onDisappear { isVisible = false }
            }
        }
    }

    private func productChanged(_ state: Product.TaskState) {
        switch state {
        case .unavailable, .failure: isUnavailable = true
        case .loading, .success: break
        @unknown default: break
        }
    }

    private func restore() {
        isRestoring = true
        notice = nil
        Task {
            show(await status.restore())
            isRestoring = false
        }
    }

    /// Escreve a resposta sob os botões e a fala ao VoiceOver, que não vê uma linha nova aparecer longe do foco.
    private func show(_ notice: SupporterStatus.Notice?) {
        self.notice = notice
        if let notice, isVisible { AccessibilityNotification.Announcement(notice.message).post() }
    }
}
