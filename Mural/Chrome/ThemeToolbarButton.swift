import MuralKit
import SwiftUI

/// O botão de tema da barra da janela: abre um popover para escolher a paleta do mural da aba ativa, que fica guardada no
/// estado de visualização dele. "Usar o padrão do app" tira o tema próprio; o padrão em si muda nos Ajustes.
struct ThemeToolbarButton: View {
    let tabs: MuralTabs
    @State private var isPresented = false

    private var store: ThemeStore { .shared }

    /// "Quente" quando o mural tem tema próprio; "Padrão (Neutro)" quando segue o app.
    private var currentTheme: String {
        if let name = tabs.selectedThemeName, let own = ThemePalette(rawValue: name) { return own.title }
        return "Padrão (\(store.defaultPalette.title))"
    }

    var body: some View {
        let session = tabs.selected?.session
        Button("Tema", systemImage: "paintpalette") { isPresented.toggle() }
            // O estado de visualização só aceita gravação depois que o mural terminou de restaurar a posição.
            .disabled(session?.restorationPhase != .ready)
            .help("Tema do mural: \(currentTheme)")
            .accessibilityValue(currentTheme)
            .accessibilityIdentifier("toolbar-theme")
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                if let session {
                    ThemePopover(session: session, store: store, dismiss: { isPresented = false })
                }
            }
            // O popover é do mural da aba: trocar de aba o fecha.
            .onChange(of: tabs.selectedID) { _, _ in isPresented = false }
    }
}

private struct ThemePopover: View {
    let session: BoardWindowSession
    let store: ThemeStore
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ThemePalettePicker(
                optionalSelection: Binding(
                    get: { session.themePalette.flatMap(ThemePalette.init(rawValue:)) },
                    // Escolher a paleta que já vale por padrão também grava: o mural passa a ter tema próprio.
                    set: { if let palette = $0 { session.setThemePalette(palette.rawValue) } }
                ),
                identifierPrefix: "theme")
            Divider()
            Button("Usar o padrão do app") {
                session.setThemePalette(nil)
                dismiss()
            }
            .disabled(session.themePalette == nil)
            .accessibilityIdentifier("theme-use-default")
        }
        .padding(16)
        .frame(minWidth: 220)
    }
}
