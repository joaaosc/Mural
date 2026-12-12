import SwiftUI

/// A aba Painel dos Ajustes: o atalho que abre o painel da barra de menus de qualquer app e o lugar onde ele abre.
struct PanelSettingsView: View {
    let hotKeys: PanelHotKeyCenter
    let position: MenuBarPanelPosition
    /// Guardada ao contrário (`true` esconde): o padrão, sem nada gravado, é mostrar. O coordenador do ícone a observa.
    @AppStorage(MenuBarIconCoordinator.iconHiddenKey, store: AppearancePreferences.appDefaults) private var iconHidden = false
    @AppStorage(MenuBarIconAction.storageKey, store: AppearancePreferences.appDefaults) private var iconAction = MenuBarIconAction.default

    var body: some View {
        @Bindable var position = position
        Form {
            Section {
                Toggle("Mostrar ícone na barra de menus", isOn: Binding(get: { !iconHidden }, set: { iconHidden = !$0 }))
                    .accessibilityIdentifier("settings-menu-bar-icon")
                Picker("Ao clicar no ícone", selection: $iconAction) {
                    ForEach(MenuBarIconAction.allCases) { action in
                        Text(action.title).tag(action)
                    }
                }
                .disabled(iconHidden)
                .accessibilityIdentifier("settings-menu-bar-icon-action")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        """
                        O atalho, o botão da barra da janela, o menu Janela e o ícone no Dock abrem sempre o painel; \
                        só o clique no ícone da barra de menus segue a escolha acima.
                        """
                    )
                    if iconHidden, hotKeys.hotKey == nil || hotKeys.failure != nil {
                        Label {
                            Text("Sem o ícone e sem um atalho valendo, restam o botão da janela, o menu Janela e o Dock.")
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                        }
                        .accessibilityIdentifier("settings-no-hotkey-warning")
                    }
                }
            }

            Section {
                HotKeyRecorderView(center: hotKeys)
            } header: {
                Text("Atalho")
            } footer: {
                Text(
                    "Abre e fecha o painel de qualquer app, sem pedir permissão de Acessibilidade. O padrão é \(PanelHotKey.standard.displayString): grave outra combinação ou remova o atalho no menu ao lado. Se o macOS ou outro app já usar a combinação, escolha outra.",
                    comment: "Instrução do atalho padrão do painel; o valor interpolado é a combinação de teclas padrão."
                )
            }

            Section {
                Toggle("Lembrar onde o painel foi deixado", isOn: $position.remembersPosition)
                    .accessibilityIdentifier("settings-remember-position")
                Button("Voltar o painel para junto do ícone", action: position.forget)
                    .disabled(position.savedTopLeft == nil)
                    .accessibilityIdentifier("settings-reset-position")
            } header: {
                Text("Posição")
            } footer: {
                Text("Arraste o painel pelo fundo para mudá-lo de lugar; ele abre ali da próxima vez.")
            }
        }
        .formStyle(.grouped)
    }
}

#Preview("Painel") {
    PanelSettingsView(hotKeys: PanelHotKeyCenter(isEnabled: false), position: MenuBarPanelPosition())
        .frame(width: 500)
}
