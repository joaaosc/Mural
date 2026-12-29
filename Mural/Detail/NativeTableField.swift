import SwiftUI

/// Um campo da tabela criada no mural. Guarda o que se digita até a pessoa sair dele, para um número pela metade não virar texto.
struct NativeTableField: View {
    let text: String
    let label: String
    let prompt: String
    let isTrailing: Bool
    let place: TableCellDraft.Place
    @FocusState.Binding var focus: TableCellDraft.Place?
    /// `false` quando o texto não cabe numa célula.
    let onDraft: (TableCellDraft?) -> Bool
    let onCommit: () -> Void
    let onReturn: () -> Void
    /// Setas para cima e para baixo: a quantas linhas daqui.
    let onMove: (Int) -> Void

    @State private var draft = ""

    var body: some View {
        TextField(label, text: $draft, prompt: Text(prompt))
            .textFieldStyle(.plain)
            .labelsHidden()
            .monospacedDigit()
            .multilineTextAlignment(isTrailing ? .trailing : .leading)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                if focus == place { Rectangle().strokeBorder(.tint, lineWidth: 2) }
            }
            .focused($focus, equals: place)
            .onSubmit(onReturn)
            .onKeyPress(.upArrow) { move(-1) }
            .onKeyPress(.downArrow) { move(1) }
            .onKeyPress(.escape) {
                guard draft != text else { return .ignored }
                draft = text
                return .handled
            }
            .onChange(of: text, initial: true) { draft = text }
            .onChange(of: draft) { previous, _ in
                guard focus == place else { return }
                // O que não cabe é recusado inteiro: o campo volta ao que estava.
                if !onDraft(draft == text ? nil : TableCellDraft(place: place, text: draft)) { draft = previous }
            }
            .onChange(of: focus == place) { _, isFocused in
                guard !isFocused else { return }
                onCommit()
                // O que não mudou o valor ("1,5 " no lugar de "1,5") volta a aparecer como a tabela o mostra.
                draft = text
            }
    }

    private func move(_ rows: Int) -> KeyPress.Result {
        onMove(rows)
        return .handled
    }
}
