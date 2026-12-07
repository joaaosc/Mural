import SwiftUI

/// Uma linha da lista do Abrir Rápido: símbolo, título com as letras achadas em negrito, contexto e, para comandos, o atalho.
/// A linha escolhida usa preenchimento (o painel já é de vidro); o estado vai no rótulo de acessibilidade, num elemento só.
struct QuickOpenRow: View {
    let row: QuickOpenModel.Row
    let position: Int
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        let item = row.item
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(Self.highlighted(item.title, row.positions))
                    .lineLimit(1)
                if let detail = item.detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let shortcut = item.shortcut {
                    Text(shortcut)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: QuickOpenPanel.rowHeight)
            // 12 = 20 do painel menos 8 de recuo da lista (concêntrico por construção). `ConcentricRectangle` dentro da rolagem não
            // arredondou o canto na tela (medido), então o raio é fixo.
            .background(isSelected ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("quick-open-row-\(position)")
    }

    private var accessibilityText: String {
        let item = row.item
        var parts = [item.title, String(localized: item.kind.spokenName)]
        if let detail = item.detail {
            parts.append(String(localized: "em \(detail)", comment: "Contexto falado de um resultado; valor: trilha de pastas do cartão"))
        }
        if let shortcut = item.shortcut {
            parts.append(String(localized: "atalho \(shortcut)", comment: "Atalho falado de um comando; valor: combinação de teclas"))
        }
        if isSelected { parts.append(String(localized: "selecionado", comment: "Estado da linha escolhida no Abrir Rápido")) }
        return parts.joined(separator: ", ")
    }

    /// O título com as letras que casaram em negrito.
    static func highlighted(_ title: String, _ positions: [Int]) -> AttributedString {
        var attributed = AttributedString(title)
        for position in positions {
            let characters = attributed.characters
            guard position < characters.count else { continue }
            let start = characters.index(characters.startIndex, offsetBy: position)
            attributed[start..<characters.index(after: start)].inlinePresentationIntent = .stronglyEmphasized
        }
        return attributed
    }
}
