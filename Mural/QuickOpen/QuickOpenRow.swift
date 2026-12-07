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
        let title = item.title
        let kind = String(localized: item.kind.spokenName)
        switch (item.detail, item.shortcut, isSelected) {
        case (nil, nil, false):
            return String(
                localized: "\(title), \(kind)",
                comment: "Linha do Abrir Rápido para o VoiceOver; primeiro valor: título; segundo: tipo (mural, cartão ou comando)")
        case (nil, nil, true):
            return String(
                localized: "\(title), \(kind), selecionado",
                comment:
                    "Linha selecionada do Abrir Rápido para o VoiceOver; primeiro valor: título; segundo: tipo (mural, cartão ou comando)")
        case (let detail?, nil, false):
            return String(
                localized: "\(title), \(kind), em \(detail)",
                comment:
                    "Linha do Abrir Rápido com contexto para o VoiceOver; valores: título, tipo (mural, cartão ou comando) e trilha de pastas"
            )
        case (let detail?, nil, true):
            return String(
                localized: "\(title), \(kind), em \(detail), selecionado",
                comment:
                    "Linha selecionada do Abrir Rápido com contexto para o VoiceOver; valores: título, tipo (mural, cartão ou comando) e trilha de pastas"
            )
        case (nil, let shortcut?, false):
            return String(
                localized: "\(title), \(kind), atalho \(shortcut)",
                comment:
                    "Comando do Abrir Rápido com atalho para o VoiceOver; valores: título, tipo (mural, cartão ou comando) e combinação de teclas"
            )
        case (nil, let shortcut?, true):
            return String(
                localized: "\(title), \(kind), atalho \(shortcut), selecionado",
                comment:
                    "Comando selecionado do Abrir Rápido com atalho para o VoiceOver; valores: título, tipo (mural, cartão ou comando) e combinação de teclas"
            )
        case (let detail?, let shortcut?, false):
            return String(
                localized: "\(title), \(kind), em \(detail), atalho \(shortcut)",
                comment:
                    "Linha do Abrir Rápido com contexto e atalho para o VoiceOver; valores: título, tipo, trilha de pastas e combinação de teclas"
            )
        case (let detail?, let shortcut?, true):
            return String(
                localized: "\(title), \(kind), em \(detail), atalho \(shortcut), selecionado",
                comment:
                    "Linha selecionada do Abrir Rápido com contexto e atalho para o VoiceOver; valores: título, tipo, trilha de pastas e combinação de teclas"
            )
        }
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
