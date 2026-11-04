import SwiftUI

/// O seletor segmentado no alto da barra lateral. Mostra só os ícones; o rótulo de acessibilidade de cada segmento é o texto.
struct SidebarModePicker: View {
    let tabs: MuralTabs

    var body: some View {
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
        // Alinhado com o campo de busca, que tem 18 de margem.
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }
}
