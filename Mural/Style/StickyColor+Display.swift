import Foundation
import MuralKit

extension StickyColor {
    /// Nome da cor para a acessibilidade e a dica do ponteiro.
    var displayName: String {
        switch self {
        case .yellow: String(localized: "Amarelo", comment: "Nome da cor de uma nota adesiva")
        case .pink: String(localized: "Rosa", comment: "Nome da cor de uma nota adesiva")
        case .orange: String(localized: "Laranja", comment: "Nome da cor de uma nota adesiva")
        case .blue: String(localized: "Azul", comment: "Nome da cor de uma nota adesiva")
        case .green: String(localized: "Verde", comment: "Nome da cor de uma nota adesiva")
        }
    }
}
