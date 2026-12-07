import SwiftUI

/// Uma linha do painel de leitura (sumário e páginas): botão sem borda, título à esquerda e número da página à direita.
///
/// Botão, e não uma `List` com seleção: a lista ficaria com o teclado a cada clique, como a lista de murais evita.
struct ReadingPanelRow: View {
    let title: String
    /// Número da página como a pessoa lê (a partir de 1); `nil` quando a linha não aponta para uma página.
    let pageNumber: Int?
    /// Recuo por nível do sumário.
    var level = 0
    var isSelected = false
    /// Falso quando a linha não leva a lugar nenhum (item do sumário sem destino).
    var isEnabled = true
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if let pageNumber {
                    Text(pageNumber, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(min(level, 7)) * 12)
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if isSelected { SelectionHighlight(shape: .rect(cornerRadius: 8), tinted: true, opacity: 0.18) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        // Texto e estado no RÓTULO de um elemento só (o valor de elemento que não é controle não chega ao XCUITest).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier)
    }

    private var accessibilityText: String {
        switch (pageNumber, isSelected) {
        case (let page?, true):
            return String(
                localized: "\(title), página \(page), selecionado",
                comment: "Fala de uma linha selecionada do painel de leitura. Valores: título da seção e número da página.")
        case (let page?, false):
            return String(
                localized: "\(title), página \(page)",
                comment: "Fala de uma linha do painel de leitura. Valores: título da seção e número da página.")
        case (nil, true):
            return String(
                localized: "\(title), selecionado",
                comment: "Fala de uma linha selecionada do painel de leitura sem número de página. Valor: título da seção.")
        case (nil, false):
            return title
        }
    }
}
