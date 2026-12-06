import MuralKit
import MuralSearch
import SwiftUI

/// Uma linha de resultado: símbolo do tipo, título, trilha de pastas, trecho com o achado realçado e etiquetas.
struct SearchHitRow: View {
    let hit: SearchHit
    @Environment(MuralTabs.self) private var tabs
    @State private var isHovering = false

    private var document: SearchDocument { hit.document }

    var body: some View {
        Button {
            tabs.search?.open(hit, tabs: tabs)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.highlighted(Self.shownTitle(of: document), hit.titleMatches))
                        .lineLimit(1)
                    if !document.path.isEmpty {
                        Text(document.path.joined(separator: " › "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let place = Self.locationDescription(of: hit) {
                        Text(place)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let snippet = hit.snippet {
                        Text(Self.highlighted(snippet.text, snippet.matches))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if !document.tags.isEmpty {
                        tagCapsules
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovering ? AnyShapeStyle(Color.primary.opacity(0.07)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 8))
            .contentShape(.rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("search-hit-\(identifier)")
    }

    private var tagCapsules: some View {
        HStack(spacing: 4) {
            ForEach(document.tags, id: \.self) { name in
                Text(name)
                    .font(.caption2)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(capsuleFill(for: name), in: .capsule)
            }
        }
    }

    private func capsuleFill(for name: String) -> AnyShapeStyle {
        if let color = tabs.organization?.organization.tagColor(for: name)?.color {
            return AnyShapeStyle(color.opacity(0.35))
        }
        return AnyShapeStyle(Color.primary.opacity(0.12))
    }

    /// O título da linha: o do documento; foto ou vídeo sem título, o tipo; o resto, "Sem título".
    static func shownTitle(of document: SearchDocument) -> String {
        if case .card(let kind) = document.kind {
            let name = CardAccessibilityValue.name(kind: kind, title: document.title)
            if !name.isEmpty { return name }
        }
        return document.title.isEmpty
            ? String(localized: "Sem título", comment: "Título mostrado numa linha de resultado de busca quando o cartão não tem título")
            : document.title
    }

    private var symbol: String {
        switch document.kind {
        case .board: "rectangle.on.rectangle"
        case .freeText: "text.alignleft"
        case .diagram: "flowchart"
        case .card(let kind): kind.creationSymbol
        }
    }

    private var identifier: String {
        switch document.id {
        case .board(let id): id.rawValue.uuidString
        case .item(_, let id), .freeText(_, let id), .diagram(_, let id): id.uuidString
        }
    }

    private var accessibilityText: String {
        let place = ([document.boardName] + document.path).joined(separator: " › ")
        let title = Self.shownTitle(of: document)
        guard let found = Self.locationDescription(of: hit) else {
            return String(
                localized: "\(title), em \(place)",
                comment: "Rótulo de acessibilidade de um resultado de busca: título do cartão e o lugar dele (mural e pastas)")
        }
        return String(
            localized: "\(title), em \(place), achado \(found)",
            comment:
                "Rótulo de acessibilidade de um resultado de busca: título do cartão, o lugar dele (mural e pastas) e onde o termo foi achado (ex.: no texto)"
        )
    }

    /// Onde a consulta apareceu neste resultado. Sem campo e sem realce no título, a consulta era só de filtros: nada a dizer.
    static func locationDescription(of hit: SearchHit) -> String? {
        if let field = hit.field {
            guard let location = hit.location else { return field.foundDescription }
            return String(
                localized: "\(field.foundDescription), \(location.foundDescription)",
                comment: "Resultado de busca: onde o termo foi achado (ex.: no texto) seguido da página ou do capítulo (ex.: página 12)")
        }
        guard !hit.titleMatches.isEmpty else { return nil }
        return hit.document.kind == .board
            ? String(localized: "no nome do mural", comment: "Resultado de busca: o termo foi achado no nome do mural")
            : SearchField.title.foundDescription
    }

    /// O texto com os intervalos achados em negrito e fundo amarelo.
    static func highlighted(_ text: String, _ ranges: [Range<String.Index>]) -> AttributedString {
        var attributed = AttributedString(text)
        for range in ranges {
            guard let converted = Range(range, in: attributed) else { continue }
            attributed[converted].backgroundColor = Color.yellow.opacity(0.35)
            attributed[converted].inlinePresentationIntent = .stronglyEmphasized
        }
        return attributed
    }
}
