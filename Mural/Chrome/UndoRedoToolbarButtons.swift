import SwiftUI

/// Desfazer da barra da janela, com o nome da ação na dica ("Desfazer Mover"). Age no desfazer da janela, o mesmo do
/// menu Editar. É um item da barra por si só: desfazer e refazer vizinhos formam um grupo só no sistema.
struct UndoToolbarButton: View {
    let state: UndoState

    var body: some View {
        Button("Desfazer", systemImage: "arrow.uturn.backward") { state.undo() }
            .disabled(!state.canUndo)
            .help(ToolbarHelp.text("Desfazer", actionName: state.undoActionName))
            .accessibilityIdentifier("toolbar-undo")
    }
}

/// Refazer da barra da janela, a outra metade do grupo de histórico.
struct RedoToolbarButton: View {
    let state: UndoState

    var body: some View {
        Button("Refazer", systemImage: "arrow.uturn.forward") { state.redo() }
            .disabled(!state.canRedo)
            .help(ToolbarHelp.text("Refazer", actionName: state.redoActionName))
            .accessibilityIdentifier("toolbar-redo")
    }
}

private enum ToolbarHelp {
    static func text(_ verb: String, actionName: String) -> String {
        actionName.isEmpty ? verb : "\(verb) \(actionName)"
    }
}
