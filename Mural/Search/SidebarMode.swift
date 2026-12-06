import Foundation

/// O painel que a barra lateral mostra: a lista de murais (com a busca no campo do topo) ou as ferramentas de desenho.
enum SidebarMode: String, CaseIterable, Identifiable {
    case murals
    case draw
    case diagrams

    var id: String { rawValue }

    var title: String {
        switch self {
        case .murals: String(localized: "Murais", comment: "Modo da barra lateral: lista de murais (cada mural é um quadro de cartões)")
        case .draw: String(localized: "Desenhar", comment: "Modo da barra lateral: ferramentas de desenho à mão livre")
        case .diagrams: String(localized: "Diagramas", comment: "Modo da barra lateral: ferramentas de diagramas")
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
        case .murals: String(localized: "Lista de murais", comment: "Dica do segmento da barra lateral que mostra a lista de murais")
        case .draw:
            String(localized: "Ferramentas de desenho", comment: "Dica do segmento da barra lateral que mostra as ferramentas de desenho")
        case .diagrams:
            String(
                localized: "Ferramentas de diagramas", comment: "Dica do segmento da barra lateral que mostra as ferramentas de diagramas")
        }
    }

    /// O texto de fundo do campo de busca; o modo Desenhar não tem campo.
    var searchPrompt: String {
        switch self {
        case .murals: String(localized: "Buscar nos murais", comment: "Texto de fundo do campo de busca da barra lateral")
        case .draw, .diagrams: ""
        }
    }

    var accessibilityIdentifier: String { "sidebar-mode-\(rawValue)" }
}
