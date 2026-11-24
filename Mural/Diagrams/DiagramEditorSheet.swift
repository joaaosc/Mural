import MuralDiagram
import MuralKit
import SwiftUI

/// A folha que edita um diagrama que já está no mural: o mesmo editor do painel, com Esc para cancelar e Return (ou ⌘↩) para salvar.
/// Ela só fecha quando o mural aceitou a edição; se não aceitou, fica aberta com o motivo, para a edição não sumir sem aviso.
struct DiagramEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: DiagramEditorModel
    @State private var saveError: String?
    @State private var confirmsDiscard = false
    private let item: BoardDiagram
    private let title: String
    /// Grava a edição; `false` quando o mural não a aceitou.
    private let onSave: (BoardDiagram) -> Bool

    init(item: BoardDiagram, title: String = "Editar Diagrama", onSave: @escaping (BoardDiagram) -> Bool) {
        self.item = item
        self.title = title
        self.onSave = onSave
        _model = State(initialValue: DiagramEditorModel(diagram: item.diagram))
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "point.3.connected.trianglepath.dotted", title: title,
                subtitle: "Nós, textos e ligações. Return salva, Esc cancela.")
            ScrollView {
                DiagramEditorView(model: model, previewHeight: 320).padding([.horizontal, .bottom])
            }
            Divider()
            if let saveError {
                Label(saveError, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding([.horizontal, .top])
                    .accessibilityIdentifier("diagram-editor-save-error")
            }
            HStack {
                Button("Cancelar", role: .cancel) { cancel() }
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
                    .disabled(!model.isValid || !model.hasNodes)
                    .accessibilityIdentifier("diagram-editor-save")
            }
            .padding()
        }
        // Redimensionável como as outras folhas: faixa de tamanhos + `.fitted` (ver `integrationSheetSize`).
        .frame(minWidth: 520, idealWidth: 560, maxWidth: 1_100, minHeight: 480, idealHeight: 640, maxHeight: 900)
        .presentationSizing(.fitted)
        .confirmationDialog("Descartar as mudanças do diagrama?", isPresented: $confirmsDiscard) {
            Button("Descartar", role: .destructive) { dismiss() }
            Button("Continuar editando", role: .cancel) {}
        }
    }

    /// Esc e Cancelar: com o diagrama mudado, pergunta antes de jogar a edição fora.
    private func cancel() {
        if model.diagram == item.diagram { dismiss() } else { confirmsDiscard = true }
    }

    private func save() {
        guard model.isValid, model.hasNodes else { return }
        var saved = item
        saved.diagram = model.finalDiagram
        guard saved.isValid else { return refuse("O diagrama passa dos limites do mural e não foi salvo.") }
        guard onSave(saved) else {
            return refuse("O diagrama não foi salvo: o mural ficou somente leitura.")
        }
        dismiss()
    }

    private func refuse(_ message: String) {
        saveError = message
        AccessibilityNotification.Announcement(message).post()
    }
}
