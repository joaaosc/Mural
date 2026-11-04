import MuralKit
import MuralSearch
import SwiftUI

/// O corpo da barra lateral no modo Buscar: etiquetas com o campo vazio, senão os resultados agrupados por mural.
/// Botões numa `ScrollView`, e não uma `List` com seleção: a lista ficaria com o teclado e o ⌘V não chegaria ao mural.
struct SearchResultsView: View {
    @Environment(MuralTabs.self) private var tabs

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                content
            }
            .padding(.horizontal, 10)
            .padding(.top, 4)
        }
        .onChange(of: tabs.libraryQuery, initial: true) {
            tabs.search?.query = tabs.libraryQuery
        }
    }

    @ViewBuilder
    private var content: some View {
        if let search = tabs.search {
            if let results = search.results {
                resultsList(results)
            } else if case .indexing(let done, let total) = search.phase, !tabs.libraryQuery.isEmpty {
                ProgressView("Indexando \(done) de \(total) murais…")
                    .controlSize(.small)
                    .padding(8)
                    .accessibilityIdentifier("search-indexing")
            } else {
                TagPaneView(search: search)
            }
        } else {
            ContentUnavailableView("Busca indisponível", systemImage: "magnifyingglass")
        }
    }

    @ViewBuilder
    private func resultsList(_ results: SearchResults) -> some View {
        if results.groups.isEmpty {
            if case .indexing(let done, let total) = tabs.search?.phase {
                ProgressView("Indexando \(done) de \(total) murais…")
                    .controlSize(.small)
                    .padding(8)
                    .accessibilityIdentifier("search-indexing")
            } else {
                ContentUnavailableView.search(text: tabs.libraryQuery)
            }
        } else {
            Text(summary(results))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
                .accessibilityIdentifier("search-summary")
            ForEach(results.groups) { group in
                Text(group.boardName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.top, 8)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("search-group-\(group.boardID.rawValue.uuidString)")
                ForEach(group.hits) { hit in
                    SearchHitRow(hit: hit)
                }
            }
        }
    }

    /// "12 resultados em 3 murais", ou "mais de 200 resultados em 3 murais" quando a lista foi cortada.
    private func summary(_ results: SearchResults) -> String {
        let hits = results.totalHits
        let boards = results.groups.count
        let hitsText = results.isTruncated ? "mais de \(hits) resultados" : (hits == 1 ? "1 resultado" : "\(hits) resultados")
        return "\(hitsText) em \(boards == 1 ? "1 mural" : "\(boards) murais")"
    }
}
