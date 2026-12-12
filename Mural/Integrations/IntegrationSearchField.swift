import SwiftUI

/// O campo de busca das folhas de "adicionar por app": lupa, texto de apoio, botão de limpar e o teclado nele ao abrir, com o
/// mesmo desenho do campo da barra lateral. O Esc continua sendo o da folha (Cancelar), e o Return, o do botão padrão.
struct IntegrationSearchField: View {
    let prompt: String
    @Binding var text: String
    /// O id de acessibilidade do campo (o do botão de limpar é este com "-clear").
    let identifier: String
    /// Return no campo, além do botão padrão da folha (Lugares adiciona o que estiver escolhido); `nil` deixa só o botão.
    var onSubmit: (() -> Void)?
    /// Seta para baixo no campo (Lugares passa o teclado para a lista); `nil` ignora.
    var onDownArrow: (() -> KeyPress.Result)?

    /// O foco mora aqui, na mesma view do `TextField`.
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit { onSubmit?() }
                .onKeyPress(.downArrow) { onDownArrow?() ?? .ignored }
                .accessibilityIdentifier(identifier)
            if !text.isEmpty {
                Button("Limpar busca", systemImage: "xmark.circle.fill") {
                    text = ""
                    isFocused = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier(identifier + "-clear")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.fill.quaternary, in: .capsule)
        .padding(12)
        .task {
            isFocused = true
            // Foco pedido durante a animação da folha pode não pegar: pede de novo quando ela assenta.
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard !Task.isCancelled else { return }
            if !isFocused { isFocused = true }
        }
    }
}
