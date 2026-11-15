import SwiftUI

/// Extensões instaladas: o navegador do sistema liga e desliga cada uma; o Mural só avisa o que aguarda aprovação.
struct ExtensionsInstalledSection: View {
    let catalog: MuralExtensionCatalog

    var body: some View {
        Section("Extensões instaladas") {
            if catalog.unapprovedCount > 0 {
                Label(
                    "^[\(catalog.unapprovedCount) extensão aguarda](inflect: true) a sua aprovação na lista abaixo.",
                    systemImage: "exclamationmark.shield"
                )
                .accessibilityIdentifier("extensions-unapproved")
            }
            if catalog.identities.isEmpty && catalog.unapprovedCount == 0 {
                ContentUnavailableView(
                    "Nenhuma extensão ativa", systemImage: "puzzlepiece.extension",
                    description: Text(
                        "Instale um app que traga extensões para o Mural e ative a extensão na lista abaixo.")
                )
                .accessibilityIdentifier("extensions-empty")
            }
            ExtensionBrowser()
                .frame(minHeight: 160, idealHeight: 200)
                .accessibilityIdentifier("extensions-installed")
            if let error = catalog.error {
                Text(error)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("extensions-catalog-error")
            }
        }
    }
}

#if DEBUG
#Preview("Sem extensões") {
    Form { ExtensionsInstalledSection(catalog: MuralExtensionCatalog()) }
        .formStyle(.grouped)
}
#endif
