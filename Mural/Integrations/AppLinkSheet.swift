import MuralKit
import SwiftUI

/// Folha mínima para colar o link copiado de um app da Apple e criar o cartão (a Fase C a enriquece).
struct AppLinkSheet: View {
    let app: AppLinkApp
    /// Devolve a mensagem de erro, ou `nil` quando o cartão foi criado.
    var onAdd: (String) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Adicionar do \(app.displayName)")
                .font(.headline)
            Text("Cole o link copiado em Compartilhar › Copiar Link.")
                .font(.callout)
                .foregroundStyle(.secondary)
            TextField("Link", text: $text)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("app-link-field")
                .onSubmit(add)
            if let errorMessage {
                Text(errorMessage).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Adicionar", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func add() {
        if let message = onAdd(text) { errorMessage = message } else { dismiss() }
    }
}
