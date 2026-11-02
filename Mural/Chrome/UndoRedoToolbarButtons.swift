import SwiftUI

/// Desfazer e refazer da barra da janela, com o nome da ação na dica ("Desfazer Mover"). Agem no desfazer da janela, o
/// mesmo do menu Editar.
struct UndoRedoToolbarButtons: View {
    let state: UndoState

    var body: some View {
        HStack(spacing: 0) {
            Button("Desfazer", systemImage: "arrow.uturn.backward") { state.undo() }
                .disabled(!state.canUndo)
                .help(Self.help("Desfazer", actionName: state.undoActionName))
                .accessibilityIdentifier("toolbar-undo")
            Button("Refazer", systemImage: "arrow.uturn.forward") { state.redo() }
                .disabled(!state.canRedo)
                .help(Self.help("Refazer", actionName: state.redoActionName))
                .accessibilityIdentifier("toolbar-redo")
        }
    }

    private static func help(_ verb: String, actionName: String) -> String {
        actionName.isEmpty ? verb : "\(verb) \(actionName)"
    }
}
