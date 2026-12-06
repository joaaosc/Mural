import MuralKit
import SwiftUI

/// Um mural da seção "Murais" que veio do nome na lista, antes de o índice de conteúdo ficar pronto: a busca rápida por nome.
/// Abre o mural como um clique na barra lateral.
struct SearchBoardNameRow: View {
    let entry: BoardLibraryEntry
    @Environment(MuralTabs.self) private var tabs
    @State private var isHovering = false

    var body: some View {
        Button {
            tabs.open(entry.route, title: entry.manifest.name)
            tabs.focusBoard()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "rectangle.on.rectangle")
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.manifest.name)
                        .lineLimit(1)
                    Text("no nome do mural", comment: "Resultado de busca: o termo foi achado no nome do mural")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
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
        .accessibilityLabel("\(entry.manifest.name), mural, achado no nome do mural")
        .accessibilityIdentifier("search-hit-\(entry.manifest.id.rawValue.uuidString)")
    }
}
