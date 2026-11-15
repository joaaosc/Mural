/// O que uma alteração de diagrama faz, para o desfazer ter o nome certo no menu Editar.
enum DiagramChange {
    case edit
    case move
    case resize

    var undoName: String {
        switch self {
        case .edit: "Editar Diagrama"
        case .move: "Mover Diagrama"
        case .resize: "Redimensionar Diagrama"
        }
    }
}
