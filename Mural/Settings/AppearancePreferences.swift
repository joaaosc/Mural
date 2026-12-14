import Foundation
import MuralEditorKit
import SwiftUI

/// Onde o Buvard guarda a aparência escolhida (`AppAppearance`): nas preferências do grupo de apps, para o Editor do Buvard
/// seguir a mesma escolha; nos testes, nas preferências dos testes, para uma rodada não mudar o app de verdade.
enum AppearancePreferences {
    static let store: UserDefaults = {
        let isTesting =
            LaunchConfiguration.usesIsolatedPreferences() || LaunchConfiguration.isTestHost
        guard !isTesting else { return UserDefaults(suiteName: "com.joaocosta.Mural.uitests") ?? .standard }
        return AppAppearance.sharedPreferences()
    }()

    /// As preferências comuns do app (aba dos Ajustes, boas-vindas): as de teste só nos modos de teste do app, as reais nos demais.
    /// Um lugar só para os testes de interface nunca gravarem nas preferências da pessoa.
    static var appDefaults: UserDefaults {
        LaunchConfiguration.isTestHost ? store : defaults(arguments: ProcessInfo.processInfo.arguments)
    }

    /// A escolha de `appDefaults` para uns argumentos dados (separada para o teste provar os dois caminhos).
    static func defaults(arguments: [String]) -> UserDefaults {
        LaunchConfiguration.usesIsolatedPreferences(arguments: arguments) ? store : .standard
    }

    /// Grava a escolha e aplica na hora ao app inteiro: a barra da janela e o menu Visualizar usam o mesmo caminho.
    static func choose(_ choice: AppAppearance) {
        store.set(choice.rawValue, forKey: AppAppearance.storageKey)
        AppAppearance.apply(choice)
    }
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
        .help("Automática segue o macOS; Clara e Escura valem só para o Buvard e o Editor do Buvard")
        .accessibilityIdentifier(identifier)
    }
}
