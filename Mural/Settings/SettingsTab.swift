import Foundation

/// As abas da janela de Ajustes.
enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    /// Abrir ao iniciar sessão e sair do app.
    case general
    /// O painel da barra de menus: o atalho e o lugar onde ele abre.
    case panel
    /// O que se compra no app: as extensões e o apoio.
    case extensions

    static let storageKey = "settingsTab"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "Geral", comment: "Aba Geral dos Ajustes do Buvard.")
        case .panel: String(localized: "Painel", comment: "Aba dos Ajustes que configura o painel da barra de menus.")
        case .extensions:
            String(localized: "Extensões", comment: "Aba dos Ajustes, e botão ao pé da lista de murais, com as compras no app.")
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .panel: "menubar.rectangle"
        case .extensions: "puzzlepiece.extension"
        }
    }
}
