import MuralKit
import MuralSearch
import SwiftUI

/// O que a busca mostra com o campo vazio: as etiquetas em uso, com a contagem de cartões, e as dicas de operadores.
/// Tocar numa etiqueta preenche a busca com `tag:`.
struct TagPaneView: View {
    let search: LibrarySearchModel
    @Environment(MuralTabs.self) private var tabs

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Etiquetas")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            if search.tags.isEmpty {
                Text("Nenhuma etiqueta ainda. Use Etiquetas… no menu de um cartão.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
            } else {
                ForEach(search.tags) { tag in
                    Button {
                        tabs.libraryQuery = tag.name.contains(" ") ? "tag:\"\(tag.name)\"" : "tag:\(tag.name)"
                    } label: {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(tabs.organization?.organization.tagColor(for: tag.name)?.color ?? Color.secondary)
                                .frame(width: 8, height: 8)
                                .accessibilityHidden(true)
                            Text(tag.name)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(tag.count, format: .number)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tag-pane-\(tag.name)")
                }
            }
            Text("Dicas: tag: mural: pasta: tipo: cor: \"frase\" -palavra")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.top, 12)
                .accessibilityIdentifier("search-tips")
        }
    }
}
