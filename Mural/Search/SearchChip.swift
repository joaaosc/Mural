import SwiftUI

/// A cápsula da busca, usada nas sugestões e nas fichas ativas: ponto de cor ou símbolo, título, contagem opcional e, na ficha
/// ativa, o ✕ que a remove.
struct SearchChip: View {
    let token: SearchToken
    var count: Int?
    /// A cor da etiqueta definida pela pessoa (só etiquetas); sem ela, a cápsula é neutra.
    var tagColor: Color?
    var isActive = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = token.symbol {
                Image(systemName: symbol)
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else if let color = token.color?.color ?? tagColor {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            Text(token.title)
                .lineLimit(1)
            if let count {
                Text(count, format: .number)
                    .foregroundStyle(.secondary)
            }
            if isActive {
                Image(systemName: "xmark")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(isActive ? AnyShapeStyle(.tint.opacity(0.22)) : AnyShapeStyle(Color.primary.opacity(0.12)), in: .capsule)
        .contentShape(.capsule)
    }
}

#if DEBUG
#Preview("Fichas e sugestões, 240 pt") {
    VStack(alignment: .leading, spacing: 12) {
        FlowLayout(spacing: 6) {
            SearchChip(token: .tag("urgente"), count: 2, tagColor: .red)
            SearchChip(token: .tag("ideias para a casa nova"), count: 14)
            ForEach(SearchTokenCatalog.types.prefix(4)) { SearchChip(token: $0) }
            ForEach(SearchTokenCatalog.colors.prefix(3)) { SearchChip(token: $0) }
        }
        FlowLayout(spacing: 6) {
            SearchChip(token: SearchTokenCatalog.types[0], isActive: true)
            SearchChip(token: SearchTokenCatalog.colors[4], isActive: true)
        }
    }
    .padding(18)
    .frame(width: 240)
    .background(.background)
}
#endif
