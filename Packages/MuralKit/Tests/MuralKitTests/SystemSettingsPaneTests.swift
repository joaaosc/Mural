import AppKit
import Testing

@testable import MuralKit

@Suite("Painéis dos Ajustes do Sistema")
struct SystemSettingsPaneTests {
    @Test("O identificador dos Ajustes do Sistema resolve para um app instalado")
    @MainActor
    func settingsApp() throws {
        let url = try #require(NSWorkspace.shared.urlForApplication(withBundleIdentifier: SystemSettingsPane.appBundleIdentifier))
        #expect(Bundle(url: url)?.bundleIdentifier == "com.apple.systempreferences")
    }
}
