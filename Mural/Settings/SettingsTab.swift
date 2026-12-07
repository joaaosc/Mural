import Foundation

/// As abas da janela de Ajustes.
enum SettingsTab: String, CaseIterable, Identifiable, Sendable {
    /// Abrir ao iniciar sessão e sair do app.
    case general
    /// O painel da barra de menus: o atalho e o lugar onde ele abre.
    case panel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "Geral", comment: "Aba Geral dos Ajustes do Buvard.")
        case .panel: String(localized: "Painel", comment: "Aba dos Ajustes que configura o painel da barra de menus.")
        }
    }

    var symbolName: String {
        switch self {
        case .general: "gearshape"
        case .panel: "menubar.rectangle"
        }
    }
}
