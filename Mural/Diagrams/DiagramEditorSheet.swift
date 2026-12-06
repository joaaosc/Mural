import MuralDiagram
import MuralKit
import SwiftUI

/// A folha que edita um diagrama que já está no mural: o mesmo editor do painel, com Esc para cancelar e Return (ou ⌘↩) para salvar.
/// Ela só fecha quando o mural aceitou a edição; se não aceitou, fica aberta com o motivo, para a edição não sumir sem aviso.
/// Se o diagrama foi apagado em outro Mac (`isMissing`), ela também fica aberta, com o aviso e a opção de inserir a edição como um
/// diagrama novo.
struct DiagramEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: DiagramEditorModel
    @State private var saveError: String?
    @State private var confirmsDiscard = false
    private let item: BoardDiagram
    private let title: String
    /// Grava a edição; `false` quando o mural não a aceitou.
    private let onSave: (BoardDiagram) -> Bool
    /// O diagrama que a folha edita já não está no mural: gravar por cima não tem onde.
    private let isMissing: Bool
    /// Insere a edição como um diagrama novo; `false` quando o mural não a aceitou. `nil` não oferece a opção.
    private let onInsertAsNew: ((BoardDiagram) -> Bool)?

    init(
        item: BoardDiagram, title: String = String(localized: "Editar Diagrama", comment: "Título da folha de edição de um diagrama"),
        isMissing: Bool = false,
        onSave: @escaping (BoardDiagram) -> Bool, onInsertAsNew: ((BoardDiagram) -> Bool)? = nil
    ) {
        self.item = item
        self.title = title
        self.isMissing = isMissing
        self.onSave = onSave
        self.onInsertAsNew = onInsertAsNew
        _model = State(initialValue: DiagramEditorModel(diagram: item.diagram))
    }

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "point.3.connected.trianglepath.dotted", title: title,
                subtitle: String(
                    localized: "Nós, textos e ligações. Return salva, Esc cancela.", comment: "Subtítulo da folha de edição de um diagrama")
            )
            ScrollView {
                DiagramEditorView(model: model, previewHeight: 320).padding([.horizontal, .bottom])
            }
            Divider()
            if isMissing {
                VStack(alignment: .leading, spacing: 6) {
                    ErrorMessageLabel(Self.missingMessage(canInsertAsNew: onInsertAsNew != nil))
                    if onInsertAsNew != nil {
                        Button("Inserir como Novo Diagrama") { insertAsNew() }
                            .disabled(!Self.canInsertAsNew(isValid: model.isValid, hasNodes: model.hasNodes))
                            .accessibilityIdentifier("diagram-editor-insert-as-new")
                    }
                }
                .font(.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding([.horizontal, .top])
                // Sem `.contain` o identificador iria para cada filho (aviso e botão), e o grupo não teria elemento próprio.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("diagram-editor-missing")
            }
            if let saveError {
                ErrorMessageLabel(saveError)
                    .font(.callout)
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
                    .disabled(!Self.canSave(isValid: model.isValid, hasNodes: model.hasNodes, isMissing: isMissing))
                    .accessibilityIdentifier("diagram-editor-save")
            }
            .padding()
        }
        // Redimensionável como as outras folhas: faixa de tamanhos + `.fitted` (ver `integrationSheetSize`).
        .frame(minWidth: 520, idealWidth: 560, maxWidth: 1_100, minHeight: 480, idealHeight: 640, maxHeight: 900)
        .presentationSizing(.fitted)
        .onChange(of: isMissing) { _, missing in
            guard missing else { return }
            AccessibilityNotification.Announcement(Self.missingMessage(canInsertAsNew: onInsertAsNew != nil)).post()
        }
        .confirmationDialog("Descartar as mudanças do diagrama?", isPresented: $confirmsDiscard) {
            Button("Descartar", role: .destructive) { dismiss() }
            Button("Continuar editando", role: .cancel) {}
        }
    }

    /// O aviso do diagrama apagado. Só promete inserir como diagrama novo quando o botão existe.
    static func missingMessage(canInsertAsNew: Bool) -> String {
        canInsertAsNew
            ? String(
                localized: "Este diagrama foi apagado em outro Mac. A edição continua aqui: dá para inseri-la como um diagrama novo.",
                comment: "Aviso na folha de edição quando o diagrama foi apagado em outro Mac e há o botão de inserir como novo")
            : String(
                localized: "Este diagrama foi apagado em outro Mac. A edição continua aqui.",
                comment: "Aviso na folha de edição quando o diagrama foi apagado em outro Mac")
    }

    /// Salvar vale com diagrama válido, com nós e ainda no mural: apagado em outro Mac, só resta inseri-lo como um diagrama novo.
    static func canSave(isValid: Bool, hasNodes: Bool, isMissing: Bool) -> Bool {
        isValid && hasNodes && !isMissing
    }

    /// "Inserir como Novo Diagrama" vale com diagrama válido e com nós.
    static func canInsertAsNew(isValid: Bool, hasNodes: Bool) -> Bool {
        isValid && hasNodes
    }

    /// O diagrama a gravar: o do mural (id e posição) com o conteúdo que a folha editou.
    static func edited(_ item: BoardDiagram, with diagram: Diagram) -> BoardDiagram {
        var edited = item
        edited.diagram = diagram
        return edited
    }

    /// Esc e Cancelar: com o diagrama mudado, pergunta antes de jogar a edição fora.
    private func cancel() {
        if model.diagram == item.diagram { dismiss() } else { confirmsDiscard = true }
    }

    private func save() {
        guard Self.canSave(isValid: model.isValid, hasNodes: model.hasNodes, isMissing: isMissing) else { return }
        let saved = Self.edited(item, with: model.finalDiagram)
        guard saved.isValid else {
            return refuse(
                String(localized: "O diagrama passa dos limites do mural e não foi salvo.", comment: "Erro ao salvar um diagrama"))
        }
        guard onSave(saved) else {
            return refuse(
                String(localized: "O diagrama não foi salvo: o mural ficou somente leitura.", comment: "Erro ao salvar um diagrama"))
        }
        dismiss()
    }

    /// O diagrama apagado em outro Mac volta ao mural como um diagrama novo (id novo), com o que a folha tem agora.
    private func insertAsNew() {
        guard let onInsertAsNew, Self.canInsertAsNew(isValid: model.isValid, hasNodes: model.hasNodes) else { return }
        let edited = Self.edited(item, with: model.finalDiagram)
        guard edited.isValid else {
            return refuse(
                String(localized: "O diagrama passa dos limites do mural e não foi inserido.", comment: "Erro ao inserir um diagrama"))
        }
        guard onInsertAsNew(edited) else {
            return refuse(
                String(
                    localized: "O diagrama não foi inserido: o mural não aceitou um diagrama novo.", comment: "Erro ao inserir um diagrama")
            )
        }
        dismiss()
    }

    private func refuse(_ message: String) {
        saveError = message
        AccessibilityNotification.Announcement(message).post()
    }
}
