import SwiftUI

/// O aviso no alto da lista de murais quando o arquivo de favoritos e pastas não pôde ser lido: o índice fica só na memória e
/// nada é gravado por cima. Texto discreto e sem vidro (a lista já é um painel de vidro); o texto vai no RÓTULO de um elemento só.
/// "Recomeçar…" é a saída: guarda o arquivo atual ao lado (nunca o apaga) e começa uma lista vazia e gravável.
/// Se o arquivo abriu mas a última gravação falhou, o aviso é outro e não há o que recomeçar.
struct SidebarOrganizationNotice: View {
    static let message = String(
        localized: "Favoritos e pastas não puderam ser lidos; ficam como estão até recomeçar ou reabrir o app.",
        comment: "Aviso de favoritos e pastas que não puderam ser lidos")
    static let failureMessage = String(
        localized: "Não foi possível guardar o arquivo antigo; nada foi alterado.",
        comment: "Aviso de falha ao guardar o arquivo ilegível antes de recomeçar")
    private static let saveFailedMessage = LibraryOrganizationModel.saveFailedMessage

    let organization: LibraryOrganizationModel
    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if organization.isReadOnly {
                Label(Self.message, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.message)
                    .accessibilityIdentifier("sidebar-organization-readonly")
                if organization.startOverFailed {
                    ErrorMessageLabel(Self.failureMessage)
                        .font(.caption)
                        .accessibilityIdentifier("sidebar-organization-reset-failed")
                }
                // O alvo de clique de 28 pt vai DENTRO do rótulo: um `frame` por fora do botão não aumenta a área clicável.
                Button {
                    isConfirming = true
                } label: {
                    Text("Recomeçar…")
                        .frame(minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.link)
                .font(.caption)
                .accessibilityIdentifier("sidebar-organization-reset")
            } else {
                // Só a gravação falhou: o arquivo abriu, então não há o que recomeçar; a próxima mudança tenta gravar de novo.
                ErrorMessageLabel(Self.saveFailedMessage)
                    .font(.caption)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.saveFailedMessage)
                    .accessibilityIdentifier("sidebar-organization-save-failed")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
        .confirmationDialog("Recomeçar favoritos e pastas?", isPresented: $isConfirming) {
            Button("Recomeçar") { Task { await organization.startOver() } }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(
                "O arquivo atual é guardado na pasta da biblioteca como Organization.unreadable-<data>.json, sem ser apagado, e a lista começa vazia."
            )
        }
    }
}
