import SwiftUI

/// Uma linha da lista de achados: a página (ou o capítulo, no livro) e o trecho em volta. O achado selecionado ganha o fundo de
/// destaque.
struct ReadingSearchRow: View {
    let hit: PDFSearchHit
    /// Onde o achado está, como a linha o diz: "Página 4" ou "Capítulo 3 · Título".
    let place: String
    let isCurrent: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(place)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(hit.snippet)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { if isCurrent { SelectionHighlight(shape: .rect(cornerRadius: 8), tinted: true, opacity: 0.18) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Texto e estado no RÓTULO de um elemento só (o valor de elemento que não é controle não chega ao XCUITest).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(place): \(hit.snippet)")
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("reading-search-row-\(hit.id)")
    }
}
