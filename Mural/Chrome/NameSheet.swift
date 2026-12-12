import MuralKit
import SwiftUI

/// A folha que pede um nome (novo mural, renomear mural, nova pasta, renomear cartão): campo com foco inicial, problema do nome
/// embaixo do campo e a ação bloqueada enquanto o nome for inválido. Return confirma pelo botão principal (`.defaultAction`) e Esc
/// cancela; não há `.onSubmit` para a ação não disparar duas vezes.
struct NameSheet: View {
    let title: String
    var placeholder: LocalizedStringKey = "Nome do mural"
    @Binding var text: String
    let actionTitle: LocalizedStringKey
    /// Texto de ajuda embaixo do campo, quando houver.
    var hint: LocalizedStringKey?
    /// Regra do nome, quando houver (hoje só o nome do mural tem); um problema bloqueia a ação.
    var validate: ((String) -> BoardName.Issue?)?
    let onCancel: () -> Void
    let onConfirm: () -> Void

    @FocusState private var fieldHasFocus: Bool

    private var issue: BoardName.Issue? { validate?(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline)
            TextField(placeholder, text: $text)
                .textFieldStyle(.bordered)
                .textInputBorderShape(.roundedRectangle)
                // O texto de exemplo some ao digitar e não conta como descrição para o VoiceOver.
                .accessibilityLabel(Text(placeholder))
                .focused($fieldHasFocus)
            if let hint {
                Text(hint).font(.callout).foregroundStyle(.secondary)
            }
            if let issue {
                ErrorMessageLabel(issue.message)
                    .font(.callout)
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, action: onConfirm)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(issue != nil)
            }
        }
        .padding(24)
        .frame(width: 360)
        .defaultFocus($fieldHasFocus, true)
        .onAppear { fieldHasFocus = true }
    }
}

#if DEBUG
private struct NameSheetSample: View {
    @State private var text = "Obra/Casa"

    var body: some View {
        NameSheet(
            title: "Renomear mural", text: $text, actionTitle: "Renomear", validate: BoardName.issue(in:), onCancel: {},
            onConfirm: {})
    }
}

#Preview("Nome inválido", traits: .sizeThatFitsLayout) {
    NameSheetSample()
}
#endif
