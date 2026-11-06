import Testing

@testable import MuralKit

@Suite("Painéis dos Ajustes do Sistema")
struct SystemSettingsPaneTests {
    @Test("Automação abre o painel de Privacidade › Automação")
    func automation() {
        #expect(
            SystemSettingsPane.automation.url?.absoluteString
                == "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation")
    }
}
