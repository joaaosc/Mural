import MuralKit
import SwiftUI

/// Folha que pede o endereço de um link para pôr no texto. Aceita um endereço por linha; "Inserir" só vale quando todas as linhas são
/// endereços da web (`WebLink.urls(inText:)`). Serve ao editor de texto e à nota editada dentro do mural.
public struct LinkInsertSheet: View {
    /// O título da folha: "Inserir link", ou "Transformar em link" com texto selecionado.
    let title: String
    /// Recebe os endereços, na ordem.
    let onInsert: ([URL]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @FocusState private var fieldHasFocus: Bool

    public init(title: String = "Inserir link", onInsert: @escaping ([URL]) -> Void) {
        self.title = title
        self.onInsert = onInsert
    }

    private var urls: [URL] { WebLink.urls(inText: address) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline)
            TextField("https://exemplo.com", text: $address)
                .textFieldStyle(.roundedBorder)
                .focused($fieldHasFocus)
                .onSubmit(insert)
                .accessibilityIdentifier("link-insert-field")
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Inserir", action: insert)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(urls.isEmpty)
                    .help(urls.isEmpty ? "Digite um endereço da web (https://…), um por linha." : "Inserir o link")
                    .accessibilityIdentifier("link-insert-confirm")
            }
        }
        .padding(24)
        .frame(width: 360)
        .defaultFocus($fieldHasFocus, true)
        .onAppear { fieldHasFocus = true }
    }

    private func insert() {
        let urls = urls
        guard !urls.isEmpty else { return }
        onInsert(urls)
        dismiss()
    }
}

#if DEBUG
#Preview("Inserir link, claro", traits: .sizeThatFitsLayout) {
    LinkInsertSheet(onInsert: { _ in }).preferredColorScheme(.light)
}

#Preview("Inserir link, escuro", traits: .sizeThatFitsLayout) {
    LinkInsertSheet(onInsert: { _ in }).preferredColorScheme(.dark)
}
#endif
