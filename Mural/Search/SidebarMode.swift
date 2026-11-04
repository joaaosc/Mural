import Foundation

/// O painel que a barra lateral mostra: a lista de murais, a busca de conteúdo ou as ferramentas de desenho.
enum SidebarMode: String, CaseIterable, Identifiable {
    case murals
    case search
    case draw

    var id: String { rawValue }

    var title: String {
        switch self {
        case .murals: "Murais"
        case .search: "Buscar"
        case .draw: "Desenhar"
        }
    }

    var systemImage: String {
        switch self {
        case .murals: "rectangle.on.rectangle"
        case .search: "magnifyingglass"
        case .draw: "pencil.tip"
        }
    }

    var help: String {
        switch self {
        case .murals: "Lista de murais"
        case .search: "Buscar em todos os murais"
        case .draw: "Ferramentas de desenho"
        }
    }

    /// O texto de fundo do campo de busca; o modo Desenhar não tem campo.
    var searchPrompt: String {
        switch self {
        case .murals: "Buscar mural"
        case .search: "Buscar em todos os murais"
        case .draw: ""
        }
    }

    var accessibilityIdentifier: String { "sidebar-mode-\(rawValue)" }
}
