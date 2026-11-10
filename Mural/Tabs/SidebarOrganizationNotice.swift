import SwiftUI

/// O aviso no alto da lista de murais quando o arquivo de favoritos e pastas não pôde ser lido: o índice fica só na memória e
/// nada é gravado por cima. Texto discreto e sem vidro (a lista já é um painel de vidro); o texto vai no RÓTULO de um elemento só.
struct SidebarOrganizationNotice: View {
    static let message = "Favoritos e pastas não puderam ser lidos; ficam como estão até reabrir o app."

    var body: some View {
        Label(Self.message, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.message)
            .accessibilityIdentifier("sidebar-organization-readonly")
    }
}
