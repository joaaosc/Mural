import Foundation

/// O que o clique no ícone da barra de menus abre (Ajustes › Painel): o painel com a vitrine de murais ou o editor de texto. O
/// atalho global, o menu Janela e o botão da barra da janela não passam por aqui e abrem sempre o painel.
nonisolated enum MenuBarIconAction: String, CaseIterable, Identifiable, Sendable {
    case coverflow
    case editor

    /// Chave da preferência (`@AppStorage`); o valor gravado é o `rawValue`, que não muda de nome.
    static let storageKey = "menuBarIconAction"
    static let `default` = MenuBarIconAction.coverflow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .coverflow: String(localized: "Mostrar os murais")
        case .editor: String(localized: "Abrir o editor de texto")
        }
    }

    /// A ação gravada, para quem não é SwiftUI ler; valor ausente ou desconhecido vale o padrão.
    static func stored(in defaults: UserDefaults = AppearancePreferences.appDefaults) -> MenuBarIconAction {
        defaults.string(forKey: storageKey).flatMap(MenuBarIconAction.init(rawValue:)) ?? .default
    }
}
