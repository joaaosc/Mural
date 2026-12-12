import MuralKit
import SwiftUI

/// Folha que pede o endereço de um link para pôr no texto. Aceita um endereço por linha; "Inserir" só vale quando todas as linhas são
/// endereços da web (`WebLink.urls(inText:)`). Serve ao editor de texto e à nota editada dentro do mural.
public struct LinkInsertSheet: View {
    /// O título da folha: "Inserir link", ou "Transformar em link" com texto selecionado.
    let title: String

    /// O título da folha sem texto selecionado: entra o cartão do link.
    static var insertTitle: String {
        String(localized: "Inserir link", bundle: #bundle, comment: "Título da folha que pede o endereço de um link para pôr no texto.")
    }

    /// O título da folha com texto selecionado: a seleção vira o texto do link.
    static var wrapTitle: String {
        String(
            localized: "Transformar em link", bundle: #bundle,
            comment: "Título da folha que pede o endereço de um link; o texto selecionado passa a ser o texto do link.")
    }
    /// Recebe os endereços, na ordem.
    let onInsert: ([URL]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @FocusState private var fieldHasFocus: Bool

    /// - Parameter title: o título já traduzido; sem ele, vale "Inserir link".
    public init(title: String? = nil, onInsert: @escaping ([URL]) -> Void) {
        self.title = title ?? Self.insertTitle
        self.onInsert = onInsert
    }

    private var urls: [URL] { WebLink.urls(inText: address) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline)
            TextField(
                String(
                    localized: "https://exemplo.com", bundle: #bundle,
                    comment: "Texto de exemplo no campo do endereço de um link. Use um endereço de exemplo no seu idioma."),
                text: $address,
                axis: .vertical
            )
            .textFieldStyle(.bordered)
            .textInputBorderShape(.roundedRectangle)
            .focused($fieldHasFocus)
            .onSubmit(insert)
            .accessibilityIdentifier("link-insert-field")
            HStack {
                Spacer()
                Button(
                    String(localized: "Cancelar", bundle: #bundle, comment: "Botão que fecha a folha sem inserir o link."), role: .cancel
                ) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(String(localized: "Inserir", bundle: #bundle, comment: "Botão que confirma a inserção do link."), action: insert)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(urls.isEmpty)
                    .help(
                        urls.isEmpty
                            ? String(
                                localized: "Digite um endereço da web (https://…).", bundle: #bundle,
                                comment: "Dica do botão Inserir quando o campo do link ainda não tem um endereço válido da web.")
                            : String(
                                localized: "Inserir o link", bundle: #bundle,
                                comment: "Dica do botão Inserir quando o endereço do link é válido.")
                    )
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
