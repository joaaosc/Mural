import MuralDiagram
import MuralKit
import SwiftUI

/// A folha que edita um diagrama que já está no mural: o mesmo editor do painel, com Esc para cancelar e Return (ou ⌘↩) para salvar.
struct DiagramEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: DiagramEditorModel
    private let item: BoardDiagram
    private let onSave: (BoardDiagram) -> Void

    init(item: BoardDiagram, onSave: @escaping (BoardDiagram) -> Void) {
        self.item = item
        self.onSave = onSave
        _model = State(initialValue: DiagramEditorModel(diagram: item.diagram))
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Editar Diagrama").font(.headline).padding()
            ScrollView {
                DiagramEditorView(model: model, previewHeight: 320).padding([.horizontal, .bottom])
            }
            Divider()
            HStack {
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("diagram-editor-cancel")
                Spacer()
                // ⌘↩ também salva, para quem está com o teclado num campo de texto; fora da vista, mas não escondido.
                Button("Salvar com ⌘↩") { save() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
                Button("Salvar") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.isValid)
                    .accessibilityIdentifier("diagram-editor-save")
            }
            .padding()
        }
        .frame(minWidth: 520, minHeight: 640)
    }

    private func save() {
        guard model.isValid else { return }
        var saved = item
        saved.diagram = model.finalDiagram
        guard saved.isValid else { return }
        onSave(saved)
        dismiss()
    }
}
