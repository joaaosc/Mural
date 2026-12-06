import Foundation
import MuralKit

extension ImageProportion {
    /// Nome no menu "Tamanho" de uma foto.
    var menuTitle: String {
        switch self {
        case .original: String(localized: "Foto inteira", comment: "Proporção de uma foto: sem cortar")
        case .fixed(width: 1, height: 1): String(localized: "Quadrada (1:1)", comment: "Proporção de uma foto")
        case .fixed(let width, let height) where width > height && width == 16:
            String(
                localized: "Panorâmica (\(width):\(height))", comment: "Proporção de uma foto. Os valores são largura e altura da razão.")
        case .fixed(let width, let height) where height > width && height == 16:
            String(localized: "Vertical (\(width):\(height))", comment: "Proporção de uma foto. Os valores são largura e altura da razão.")
        case .fixed(let width, let height) where width > height:
            String(localized: "Paisagem (\(width):\(height))", comment: "Proporção de uma foto. Os valores são largura e altura da razão.")
        case .fixed(let width, let height):
            String(localized: "Retrato (\(width):\(height))", comment: "Proporção de uma foto. Os valores são largura e altura da razão.")
        }
    }

    /// Texto curto da etiqueta que aparece junto do canto durante o encaixe.
    var badgeTitle: String {
        switch self {
        case .original: String(localized: "Foto inteira", comment: "Etiqueta junto do canto ao redimensionar: foto sem cortar")
        case .fixed(let width, let height): "\(width):\(height)"
        }
    }
}
