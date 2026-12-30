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
        let showsExtensions = SettingsTab.showsExtensions
        let activeSelection = Binding<SettingsTab>(
            get: { SettingsTab.resolved(selection, showsExtensions: showsExtensions) },
            set: { selection = SettingsTab.resolved($0, showsExtensions: showsExtensions) })
        TabView(selection: activeSelection) {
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
            if showsExtensions {
                Tab(SettingsTab.extensions.title, systemImage: SettingsTab.extensions.symbolName, value: .extensions) {
                    ExtensionsSettingsView()
                }
            }
        }
        .onAppear {
            if !showsExtensions, selection == .extensions { selection = .general }
        }
        .frame(width: 500, height: 570)
    }
}

#if DEBUG
#Preview("Ajustes") {
    MuralSettingsView()
}
#endif
