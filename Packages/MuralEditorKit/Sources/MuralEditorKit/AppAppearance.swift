import AppKit

/// A aparência do Buvard e do Editor do Buvard, como em Ajustes do Sistema › Aparência: seguir o macOS, sempre clara ou sempre
/// escura. Os dois apps leem a mesma escolha (gravada pelo Buvard nas preferências do grupo de apps), por isso o tipo mora
/// neste pacote, que os dois importam.
public enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    /// Segue o macOS, inclusive a troca automática entre claro e escuro ao longo do dia.
    case automatic
    case light
    case dark

    /// A chave da escolha nas preferências.
    public static let storageKey = "appAppearance"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic:
            String(
                localized: "Automática", bundle: #bundle,
                comment: "Opção de aparência do app (concorda com 'aparência'): segue o macOS, claro ou escuro.")
        case .light:
            String(localized: "Clara", bundle: #bundle, comment: "Opção de aparência do app: sempre clara (concorda com 'aparência').")
        case .dark:
            String(localized: "Escura", bundle: #bundle, comment: "Opção de aparência do app: sempre escura (concorda com 'aparência').")
        }
    }

    public var symbolName: String {
        switch self {
        case .automatic: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// A aparência do AppKit; `nil` devolve a decisão ao macOS.
    public var appearance: NSAppearance? {
        switch self {
        case .automatic: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// A escolha gravada; um valor desconhecido (de uma versão futura, por exemplo) volta a seguir o macOS.
    public static func stored(in defaults: UserDefaults) -> AppAppearance {
        defaults.string(forKey: storageKey).flatMap(AppAppearance.init(rawValue:)) ?? .automatic
    }

    /// Aplica ao app inteiro: janelas, Ajustes, popovers, folhas e painéis feitos em AppKit seguem `NSApp.appearance`.
    public static func apply(_ choice: AppAppearance) {
        NSApp.appearance = choice.appearance
    }

    /// As preferências do grupo de apps, onde o Buvard grava e o Editor do Buvard lê; sem o grupo (um teste sem o
    /// entitlement, por exemplo), as do próprio app.
    public static func sharedPreferences() -> UserDefaults {
        UserDefaults(suiteName: EditorOutbox.groupIdentifier) ?? .standard
    }
}
