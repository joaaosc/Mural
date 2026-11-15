import Foundation

/// O painel que a barra lateral mostra: a lista de murais (com a busca no campo do topo) ou as ferramentas de desenho.
enum SidebarMode: String, CaseIterable, Identifiable {
    case murals
    case draw
    case diagrams

    var id: String { rawValue }

    var title: String {
        switch self {
        case .murals: "Murais"
        case .draw: "Desenhar"
        case .diagrams: "Diagramas"
        }
    }

    var systemImage: String {
        switch self {
        case .murals: "rectangle.on.rectangle"
        case .draw: "pencil.tip"
        case .diagrams: "flowchart"
        }
    }

    var help: String {
        switch self {
        case .murals: "Lista de murais"
        case .draw: "Ferramentas de desenho"
        case .diagrams: "Ferramentas de diagramas"
        }
    }

    /// O texto de fundo do campo de busca; o modo Desenhar não tem campo.
    var searchPrompt: String {
        switch self {
        case .murals: "Buscar nos murais"
        case .draw, .diagrams: ""
        }
    }

    var accessibilityIdentifier: String { "sidebar-mode-\(rawValue)" }
}
