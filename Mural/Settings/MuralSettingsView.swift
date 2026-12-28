import SwiftUI

/// A janela de Ajustes do Buvard (cena `Settings`): uma aba por assunto, como os Ajustes dos apps do macOS.
///
/// A aba escolhida fica guardada: a janela reabre onde a pessoa estava.
struct MuralSettingsView: View {
    @AppStorage(SettingsTab.storageKey, store: AppearancePreferences.appDefaults)
    private var selection: SettingsTab = .general
    #if DEBUG
    /// As cópias no iCloud Drive; `nil` sem iCloud Drive.
    private let driveMirror: DriveMirrorController?

    init(driveMirror: DriveMirrorController? = nil) {
        self.driveMirror = driveMirror
    }
    #endif

    var body: some View {
        TabView(selection: $selection) {
            Tab(SettingsTab.general.title, systemImage: SettingsTab.general.symbolName, value: .general) {
                #if DEBUG
                GeneralSettingsView(loginItem: .shared, driveMirror: driveMirror)
                #else
                GeneralSettingsView(loginItem: .shared)
                #endif
            }
            Tab(SettingsTab.panel.title, systemImage: SettingsTab.panel.symbolName, value: .panel) {
                PanelSettingsView(hotKeys: .shared, position: .shared)
            }
            Tab(SettingsTab.extensions.title, systemImage: SettingsTab.extensions.symbolName, value: .extensions) {
                ExtensionsSettingsView()
            }
        }
        .frame(width: 500, height: 570)
    }
}

#if DEBUG
#Preview("Ajustes") {
    MuralSettingsView()
}
#endif
