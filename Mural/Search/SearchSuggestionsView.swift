import MuralKit
import MuralSearch
import SwiftUI

/// O que a busca mostra com o campo em foco e vazio: as etiquetas em uso (com a contagem de cartões), os tipos de cartão e as
/// cores. Um clique vira uma ficha e a busca roda; nada exige digitar operador.
struct SearchSuggestionsView: View {
    let search: LibrarySearchModel
    /// Com fichas já escolhidas: só o que ainda falta somar, sem a busca avançada nem os títulos vazios.
    var isCompact = false
    @Environment(MuralTabs.self) private var tabs

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isCompact || !remainingTags.isEmpty {
                section("Etiquetas") { tagsContent }
            }
            if !types.isEmpty { section("Tipos") { chips(types.map { ($0, nil) }) } }
            if !colors.isEmpty { section("Cores") { chips(colors.map { ($0, nil) }) } }
            if !isCompact { advanced }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var types: [SearchToken] { isCompact ? search.unselected(SearchTokenCatalog.types) : SearchTokenCatalog.types }
    private var colors: [SearchToken] { isCompact ? search.unselected(SearchTokenCatalog.colors) : SearchTokenCatalog.colors }
    private var remainingTags: [TagSummary] {
        isCompact ? search.tags.filter { !search.tokens.contains(.tag($0.name)) } : search.tags
    }

    @ViewBuilder
    private var tagsContent: some View {
        if remainingTags.isEmpty {
            if case .indexing(let done, let total) = search.phase {
                ProgressView("Indexando \(done) de \(total) murais…")
                    .controlSize(.small)
                    .accessibilityIdentifier("search-indexing")
            } else {
                Text("Nenhuma etiqueta ainda. Use Etiquetas… no menu de um cartão.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            chips(remainingTags.map { (SearchToken.tag($0.name), $0.count) })
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func chips(_ items: [(SearchToken, Int?)]) -> some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.0.id) { token, count in
                Button {
                    search.toggle(token)
                } label: {
                    SearchChip(token: token, count: count, tagColor: tagColor(of: token))
                }
                .buttonStyle(.plain)
                // Fora do Tab: o bloco só existe com o campo em foco; um botão dele com o teclado tiraria o foco do campo, o bloco sairia da
                // árvore e o foco se perderia. Clique e VoiceOver continuam.
                .focusable(false)
                .accessibilityLabel(count.map { "\(token.title), \($0) cartões" } ?? token.title)
                .accessibilityIdentifier("search-suggestion-\(token.kind.rawValue)-\(token.value)")
            }
        }
    }

    /// Explica, em português simples, o que dá para digitar. Recolhido: quem não precisa nem o vê.
    private var advanced: some View {
        DisclosureGroup("Busca avançada") {
            VStack(alignment: .leading, spacing: 4) {
                Text("Aspas para uma frase exata: \"café da manhã\"")
                Text("Um menos antes da palavra exclui: -rascunho")
                Text("OU junta duas buscas: gato OU cachorro")
                Text("etiqueta:nome mostra os cartões com a etiqueta")
                Text("título:nome procura só nos títulos")
                Text("tipo:foto, tipo:nota, tipo:link…")
                Text("cor:azul mostra os cartões dessa cor")
                Text("mural:nome e pasta:nome limitam a busca")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        }
        .font(.subheadline)
        // Fora do Tab: o bloco só existe com o campo em foco; um botão dele com o teclado tiraria o foco do campo, o bloco sairia da
        // árvore e o foco se perderia. Clique e VoiceOver continuam.
        .focusable(false)
        .accessibilityIdentifier("search-advanced")
    }

    private func tagColor(of token: SearchToken) -> Color? {
        guard token.kind == .tag else { return nil }
        return tabs.organization?.organization.tagColor(for: token.value)?.color
    }
}
