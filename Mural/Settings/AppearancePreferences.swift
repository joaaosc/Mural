import Foundation
import MuralEditorKit
import SwiftUI

/// Onde o Mural guarda a aparência escolhida (`AppAppearance`): nas preferências do grupo de apps, para o Editor do Mural
/// seguir a mesma escolha; nos testes, nas preferências dos testes, para uma rodada não mudar o app de verdade.
enum AppearancePreferences {
    static let store: UserDefaults = {
        let isTesting =
            LaunchConfiguration.isUITesting || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !isTesting else { return UserDefaults(suiteName: "com.joaocosta.Mural.uitests") ?? .standard }
        return AppAppearance.sharedPreferences()
    }()
}

/// Automática, Clara ou Escura, como em Ajustes do Sistema › Aparência. Usado nos Ajustes e no popover do tema: os dois
/// gravam a mesma preferência e aplicam na hora ao app inteiro.
struct AppAppearancePicker: View {
    @AppStorage(AppAppearance.storageKey, store: AppearancePreferences.store) private var choice = AppAppearance.automatic
    var identifier = "settings-appearance"

    var body: some View {
        Picker("Aparência", selection: $choice) {
            ForEach(AppAppearance.allCases) { option in
                Label(option.title, systemImage: option.symbolName).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .onChange(of: choice) { _, newChoice in AppAppearance.apply(newChoice) }
        .help("Automática segue o macOS; Clara e Escura valem só para o Mural e o Editor do Mural")
        .accessibilityIdentifier(identifier)
    }
}
