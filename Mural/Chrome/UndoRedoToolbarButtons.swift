import SwiftUI

/// Desfazer da barra da janela, com o nome da ação na dica ("Desfazer Mover"). Age no desfazer da janela, o mesmo do
/// menu Editar. É um item da barra por si só: desfazer e refazer vizinhos formam um grupo só no sistema.
///
/// Com a galeria na frente o mural da aba está escondido e o botão fica desabilitado. O Desfazer do menu Editar (⌘Z) é do
/// `UndoManager` do sistema, compartilhado pela janela; ele não passa pela sessão e continua valendo (limitação conhecida).
struct UndoToolbarButton: View {
    let state: UndoState
    @Environment(MuralTabs.self) private var tabs: MuralTabs?

    var body: some View {
        Button("Desfazer", systemImage: "arrow.uturn.backward") { state.undo() }
            .disabled(!state.canUndo || tabs?.showsGallery == true)
            .help(ToolbarHelp.text("Desfazer", actionName: state.undoActionName))
            .accessibilityIdentifier("toolbar-undo")
    }
}

/// Refazer da barra da janela, a outra metade do grupo de histórico.
struct RedoToolbarButton: View {
    let state: UndoState
    @Environment(MuralTabs.self) private var tabs: MuralTabs?

    var body: some View {
        Button("Refazer", systemImage: "arrow.uturn.forward") { state.redo() }
            .disabled(!state.canRedo || tabs?.showsGallery == true)
            .help(ToolbarHelp.text("Refazer", actionName: state.redoActionName))
            .accessibilityIdentifier("toolbar-redo")
    }
}

private enum ToolbarHelp {
    static func text(_ verb: String, actionName: String) -> String {
        actionName.isEmpty ? verb : "\(verb) \(actionName)"
    }
}
