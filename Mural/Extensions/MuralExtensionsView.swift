import ExtensionFoundation
import MuralExtensions
import SwiftUI

/// Janela de Extensões: ajuda e ajustes de quem hospeda extensões (diretriz 4.4). Não é vitrine: não lista, busca nem aponta
/// para extensões de outros desenvolvedores (diretriz 3.2.2(i)); mostra só as que já estão instaladas no Mac.
struct MuralExtensionsView: View {
    @Bindable var model: MuralExtensionRunModel
    private let catalog = MuralExtensionCatalog.shared

    var body: some View {
        Form {
            Section {
                Text(
                    """
                    Extensões acrescentam comandos ao Mural. Cada uma roda em processo separado, com acesso apenas ao texto que \
                    você autorizar em cada execução. As de outros desenvolvedores são instaladas pelos apps deles, na App Store, \
                    e começam desligadas até você ativá-las abaixo.
                    """
                )
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("extensions-intro")
            }
            ExtensionsInstalledSection(catalog: catalog)
            WordCloudPurchaseSection(purchase: model.purchase)
            ExtensionRunSection(model: model, catalog: catalog)
        }
        .formStyle(.grouped)
        .frame(minWidth: 520, minHeight: 560)
        .accessibilityIdentifier("extensions-window")
        .task { await prepare() }
        .task(id: model.selected) { await model.loadCommands() }
    }

    /// Abrir a janela é o pedido explícito da pessoa: liga o monitor, carrega o preço e atualiza os comandos guardados das
    /// extensões de terceiros.
    private func prepare() async {
        catalog.start()
        await model.purchase.refresh()
        await model.purchase.loadProduct()
        await catalog.refreshAll()
    }
}
