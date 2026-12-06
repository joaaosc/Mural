import Foundation
import MuralKit

extension StickyColor {
    /// Nome da cor para a acessibilidade e a dica do ponteiro.
    var displayName: String {
        switch self {
        case .yellow: String(localized: "Amarelo", comment: "Nome da cor de um post-it")
        case .pink: String(localized: "Rosa", comment: "Nome da cor de um post-it")
        case .orange: String(localized: "Laranja", comment: "Nome da cor de um post-it")
        case .blue: String(localized: "Azul", comment: "Nome da cor de um post-it")
        case .green: String(localized: "Verde", comment: "Nome da cor de um post-it")
        }
    }
}
