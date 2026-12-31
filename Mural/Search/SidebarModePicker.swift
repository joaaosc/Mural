import SwiftUI

/// O seletor segmentado no alto da barra lateral, com o botão do editor de texto auxiliar ao lado do modo Desenhar.
/// Mostra só os ícones; o rótulo de acessibilidade de cada controle é o texto.
struct SidebarModePicker: View {
    let tabs: MuralTabs

    var body: some View {
        HStack(spacing: 8) {
            Picker("Modo da barra lateral", selection: Bindable(tabs).sidebarMode) {
                ForEach(SidebarMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage)
                        .help(mode.help)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .labelsHidden()
            .accessibilityIdentifier("sidebar-mode")

            Button("Abrir Editor de Texto", systemImage: "square.and.pencil") {
                EditorHelperLauncher.openEditor()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.regular)
            .help("Abrir Editor de Texto")
            .accessibilityIdentifier("sidebar-text-editor")
        }
        // Alinhado com o campo de busca, que tem 18 de margem.
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }
}
