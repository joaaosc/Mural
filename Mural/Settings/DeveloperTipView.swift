import StoreKit
import SwiftUI

/// Seção nos Ajustes › Geral que convida a pessoa a apoiar o desenvolvimento independente do Buvard.
struct DeveloperTipSection: View {
    var store: DeveloperTipStore = .shared
    @Environment(\.purchase) private var purchase

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: heartSymbol)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.pink)
                        .font(.title3)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(
                            "Gostou do Buvard? Apoie o desenvolvimento independente com uma contribuição opcional.",
                            comment: "Anúncio da contribuição voluntária ao desenvolvedor nos Ajustes."
                        )
                        .fixedSize(horizontal: false, vertical: true)
                        Text(
                            "Todos os recursos do Buvard continuam disponíveis independentemente desta contribuição.",
                            comment: "Esclarecimento de que a contribuição voluntária não desbloqueia nem restringe recursos."
                        )
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                DeveloperTipControls(
                    store: store,
                    buttonIdentifier: "settings-tip-button",
                    retryIdentifier: "settings-tip-retry",
                    statusIdentifier: "settings-tip-status",
                    onPurchase: startPurchase)
            }
            .padding(.vertical, 2)
            .task { await store.loadIfNeeded() }
        } header: {
            Text("Apoiar o Buvard", comment: "Cabeçalho da seção de apoio voluntário ao desenvolvedor nos Ajustes.")
        } footer: {
            Text(
                "Compra única consumível processada pela App Store no valor exibido acima. Você pode contribuir quantas vezes quiser.",
                comment: "Nota de rodapé sobre a compra consumível voluntária nos Ajustes."
            )
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var heartSymbol: String {
        if case .thanked = store.state { return "heart.fill" }
        return "heart"
    }

    private func startPurchase() {
        Task { await store.purchase { try await purchase($0) } }
    }
}

/// Folha compacta aberta pelo botão de apoio na barra lateral, ao lado dos Ajustes.
struct DeveloperTipSheet: View {
    var store: DeveloperTipStore = .shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "heart.fill")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.pink)
                    .font(.system(size: 28))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Apoiar o Buvard", comment: "Título da janela de apoio voluntário ao desenvolvedor.")
                        .font(.title3.weight(.semibold))
                    Text(
                        "Contribuição opcional ao desenvolvedor",
                        comment: "Subtítulo da janela de apoio voluntário ao desenvolvedor."
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }

            Text(
                "O Buvard é desenvolvido de forma independente. Se ele ajuda no seu trabalho ou nos seus projetos, você pode deixar uma contribuição voluntária pela App Store.",
                comment: "Descrição da folha de apoio voluntário ao desenvolvedor."
            )
            .fixedSize(horizontal: false, vertical: true)

            Text(
                "Todos os recursos do Buvard continuam disponíveis independentemente desta contribuição.",
                comment: "Esclarecimento de que a contribuição voluntária não desbloqueia nem restringe recursos."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            DeveloperTipControls(
                store: store,
                prominent: true,
                buttonIdentifier: "tip-sheet-button",
                retryIdentifier: "tip-sheet-retry",
                statusIdentifier: "tip-sheet-status",
                onPurchase: startPurchase)

            Divider()

            HStack {
                Text(
                    "Compra única consumível processada pela App Store.",
                    comment: "Aviso curto no rodapé da folha de apoio ao desenvolvedor."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                Button("Fechar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("tip-sheet-close")
            }
        }
        .padding(20)
        .frame(minWidth: 360, idealWidth: 400, maxWidth: 440)
        .presentationSizing(.fitted)
        .task { await store.loadIfNeeded() }
    }

    private func startPurchase() {
        Task { await store.purchase { try await purchase($0) } }
    }
}

/// Botão de compra, estado de agradecimento/aprovação pendente e repetição em erro compartilhados entre Ajustes e folha.
private struct DeveloperTipControls: View {
    let store: DeveloperTipStore
    var prominent = false
    let buttonIdentifier: String
    let retryIdentifier: String
    let statusIdentifier: String
    let onPurchase: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch store.state {
            case .idle, .loading:
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Carregando oferta da App Store…", comment: "Progresso ao consultar o preço da contribuição na App Store.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier(statusIdentifier)

            case .ready(let offer):
                purchaseButton(
                    title: String(
                        localized: "Apoiar por \(offer.displayPrice)",
                        comment:
                            "Botão para fazer uma contribuição voluntária ao desenvolvedor; o valor é o preço formatado pela App Store."
                    ),
                    disabled: false)

            case .purchasing(let offer):
                HStack(spacing: 8) {
                    purchaseButton(
                        title: String(
                            localized: "Apoiar por \(offer.displayPrice)",
                            comment:
                                "Botão para fazer uma contribuição voluntária ao desenvolvedor; o valor é o preço formatado pela App Store."
                        ),
                        disabled: true)
                    ProgressView()
                        .controlSize(.small)
                }

            case .pending(let offer):
                Label {
                    Text(
                        "Aprovação pendente na App Store. Assim que for confirmada, a contribuição será concluída automaticamente.",
                        comment: "Aviso quando a compra voluntária aguarda aprovação do Pedir para Comprar."
                    )
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "clock")
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier(statusIdentifier)
                purchaseButton(
                    title: String(
                        localized: "Apoiar por \(offer.displayPrice)",
                        comment:
                            "Botão para fazer uma contribuição voluntária ao desenvolvedor; o valor é o preço formatado pela App Store."
                    ),
                    disabled: false)

            case .thanked(let offer):
                Label {
                    Text(
                        "Obrigado por apoiar o Buvard!",
                        comment: "Agradecimento exibido após concluir a contribuição voluntária ao desenvolvedor."
                    )
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                .accessibilityIdentifier(statusIdentifier)
                if let offer {
                    purchaseButton(
                        title: String(
                            localized: "Apoiar novamente por \(offer.displayPrice)",
                            comment:
                                "Botão para repetir a contribuição consumível após um agradecimento; o valor é o preço formatado pela App Store."
                        ),
                        disabled: false)
                }

            case .unavailable:
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "A oferta da App Store está indisponível no momento. Confira sua conexão e tente novamente.",
                        comment: "Aviso quando o produto de contribuição não pôde ser carregado da App Store."
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(statusIdentifier)
                    Button("Tentar novamente") {
                        Task { await store.reload() }
                    }
                    .accessibilityIdentifier(retryIdentifier)
                }
            }

            if let errorMessage = store.errorMessage {
                Label {
                    Text(errorMessage)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                .accessibilityIdentifier(statusIdentifier)
            }
        }
    }

    @ViewBuilder
    private func purchaseButton(title: String, disabled: Bool) -> some View {
        if prominent {
            Button(title, action: onPurchase)
                .buttonStyle(.borderedProminent)
                .disabled(disabled)
                .accessibilityIdentifier(buttonIdentifier)
        } else {
            Button(title, action: onPurchase)
                .disabled(disabled)
                .accessibilityIdentifier(buttonIdentifier)
        }
    }
}

#if DEBUG
#Preview("Apoiar nos Ajustes") {
    Form {
        DeveloperTipSection(
            store: DeveloperTipStore(
                client: DeveloperTipStore.Client(
                    loadProduct: {
                        DeveloperTipLoadedProduct(
                            offer: DeveloperTipOffer(
                                id: DeveloperTipProduct.id,
                                displayName: "Apoiar o Buvard",
                                description: "Contribuição opcional ao desenvolvedor.",
                                displayPrice: "US$ 4,00"),
                            storeProduct: nil)
                    },
                    purchase: { _, _ in .userCancelled })))
    }
    .formStyle(.grouped)
    .frame(width: 500)
}

#Preview("Folha de apoio") {
    DeveloperTipSheet(
        store: DeveloperTipStore(
            client: DeveloperTipStore.Client(
                loadProduct: {
                    DeveloperTipLoadedProduct(
                        offer: DeveloperTipOffer(
                            id: DeveloperTipProduct.id,
                            displayName: "Apoiar o Buvard",
                            description: "Contribuição opcional ao desenvolvedor.",
                            displayPrice: "US$ 4,00"),
                        storeProduct: nil)
                },
                purchase: { _, _ in .userCancelled })))
}
#endif
