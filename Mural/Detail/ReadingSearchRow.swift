import SwiftUI

/// Uma linha da lista de achados: a página e o trecho em volta. O achado selecionado ganha o fundo de destaque.
struct ReadingSearchRow: View {
    let hit: PDFSearchHit
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Página \(hit.pageLabel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(hit.snippet)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isCurrent ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Texto e estado no RÓTULO de um elemento só (o valor de elemento que não é controle não chega ao XCUITest).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Página \(hit.pageLabel): \(hit.snippet)")
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("reading-search-row-\(hit.id)")
    }
}
