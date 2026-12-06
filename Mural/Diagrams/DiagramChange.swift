import Foundation

/// O que uma alteração de diagrama faz, para o desfazer ter o nome certo no menu Editar.
enum DiagramChange {
    case edit
    case move
    case resize

    var undoName: String {
        switch self {
        case .edit: String(localized: "Editar Diagrama", comment: "Nome da ação no menu Editar > Desfazer")
        case .move: String(localized: "Mover Diagrama", comment: "Nome da ação no menu Editar > Desfazer")
        case .resize: String(localized: "Redimensionar Diagrama", comment: "Nome da ação no menu Editar > Desfazer")
        }
    }
}
