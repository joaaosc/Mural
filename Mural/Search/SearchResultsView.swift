import MuralKit
import MuralSearch
import SwiftUI

/// O corpo da barra lateral quando a busca está em uso: as sugestões com o campo em foco e vazio; senão os resultados, com os
/// murais cujo nome bate numa seção própria e um grupo por mural para os cartões.
/// Botões numa `ScrollView`, e não uma `List` com seleção: a lista ficaria com o teclado e o ⌘V não chegaria ao mural.
struct SearchResultsView: View {
    let search: LibrarySearchModel
    @Environment(MuralTabs.self) private var tabs

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                content
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var content: some View {
        if !search.isActive {
            SearchSuggestionsView(search: search)
                .padding(.horizontal, 8)
        } else if let results = search.results {
            resultsList(results)
        } else if case .indexing(let done, let total) = search.phase {
            indexing(done: done, total: total)
        }
    }

    private func indexing(done: Int, total: Int) -> some View {
        ProgressView("Indexando \(done) de \(total) murais…")
            .controlSize(.small)
            .padding(8)
            .accessibilityIdentifier("search-indexing")
    }

    @ViewBuilder
    private func resultsList(_ results: SearchResults) -> some View {
        if results.groups.isEmpty {
            if case .indexing(let done, let total) = search.phase {
                indexing(done: done, total: total)
            } else {
                ContentUnavailableView.search(text: search.query)
            }
        } else {
            Text(summary(results))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
                .accessibilityIdentifier("search-summary")
            let boardHits = results.groups.flatMap(\.hits).filter { $0.document.kind == .board }
            if !boardHits.isEmpty {
                sectionTitle("Murais")
                    .accessibilityIdentifier("search-section-murais")
                ForEach(boardHits) { hit in
                    SearchHitRow(hit: hit)
                }
            }
            ForEach(results.groups) { group in
                let cards = group.hits.filter { $0.document.kind != .board }
                if !cards.isEmpty {
                    sectionTitle(group.boardName)
                        .accessibilityIdentifier("search-group-\(group.boardID.rawValue.uuidString)")
                    ForEach(cards) { hit in
                        SearchHitRow(hit: hit)
                    }
                }
            }
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    /// "12 resultados em 3 murais", ou "mais de 200 resultados em 3 murais" quando a lista foi cortada.
    private func summary(_ results: SearchResults) -> String {
        let hits = results.totalHits
        let boards = results.groups.count
        let hitsText = results.isTruncated ? "mais de \(hits) resultados" : (hits == 1 ? "1 resultado" : "\(hits) resultados")
        return "\(hitsText) em \(boards == 1 ? "1 mural" : "\(boards) murais")"
    }
}
