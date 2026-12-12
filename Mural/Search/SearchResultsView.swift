import MuralKit
import MuralSearch
import SwiftUI

/// O corpo da barra lateral com a busca em uso (texto ou fichas): os resultados, com os murais cujo nome bate numa seção
/// própria e um grupo por mural para os cartões; com o campo em foco e vazio, as sugestões que faltam somar no alto.
/// Botões numa `ScrollView`, e não uma `List` com seleção: a lista ficaria com o teclado e o ⌘V não chegaria ao mural.
struct SearchResultsView: View {
    let search: LibrarySearchModel
    /// Os murais da lista: a seção "Murais" nasce deles na hora, sem esperar o índice.
    let entries: [BoardLibraryEntry]
    /// Campo em foco: com o texto vazio e fichas, as sugestões continuam à mão para somar outro filtro por clique.
    let isFieldFocused: Bool
    @Environment(MuralTabs.self) private var tabs

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                content
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .dissolvesUnderFixedBars()
    }

    @ViewBuilder
    private var content: some View {
        // Campo em foco e vazio, com fichas: só o que ainda falta somar, para somar outro filtro por clique.
        if isFieldFocused, search.query.isEmpty {
            SearchSuggestionsView(search: search, isCompact: true)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        }
        resultsBody
    }

    private func indexing(done: Int, total: Int) -> some View {
        ProgressView("Indexando \(done) de \(total) murais…")
            .controlSize(.small)
            .padding(8)
            .accessibilityIdentifier("search-indexing")
    }

    /// Murais primeiro (nome que bate, vindo do índice ou, antes dele, da lista), depois os cartões por mural.
    @ViewBuilder
    private var resultsBody: some View {
        let results = search.results
        let indexedBoardHits = results?.groups.flatMap(\.hits).filter { $0.document.kind == .board } ?? []
        let indexedIDs = Set(indexedBoardHits.map(\.document.boardID))
        let nameOnly = search.nameMatches(in: entries).filter { !indexedIDs.contains($0.manifest.id) }
        let hasCards = results?.groups.contains { group in group.hits.contains { $0.document.kind != .board } } ?? false

        if let results, !results.groups.isEmpty {
            Text(summary(results))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
                .accessibilityIdentifier("search-summary")
        }
        if !indexedBoardHits.isEmpty || !nameOnly.isEmpty {
            sectionTitle(String(localized: "Murais", comment: "Título da seção de resultados de busca com os murais cujo nome bate"))
                .accessibilityIdentifier("search-section-murais")
            ForEach(indexedBoardHits) { hit in
                SearchHitRow(hit: hit)
            }
            ForEach(nameOnly, id: \.manifest.id) { entry in
                SearchBoardNameRow(entry: entry)
            }
        }
        if let results {
            ForEach(results.groups.filter { group in group.hits.contains { $0.document.kind != .board } }) { group in
                let cards = group.hits.filter { $0.document.kind != .board }
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle(group.boardName)
                        .accessibilityIdentifier("search-group-\(group.boardID.rawValue.uuidString)")
                    ForEach(cards) { hit in
                        SearchHitRow(hit: hit)
                    }
                }
            }
        }
        if !hasCards, indexedBoardHits.isEmpty, nameOnly.isEmpty {
            if case .indexing(let done, let total) = search.phase {
                indexing(done: done, total: total)
            } else if results == nil {
                // Entre a tecla e a resposta (150 ms de espera e a varredura): sem isto o corpo piscaria em branco.
                ProgressView("Buscando…")
                    .controlSize(.small)
                    .padding(8)
                    .accessibilityIdentifier("search-searching")
            } else {
                ContentUnavailableView.search(text: search.query)
            }
        } else if !hasCards, case .indexing(let done, let total) = search.phase {
            indexing(done: done, total: total)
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
        let hitsText =
            results.isTruncated
            ? String(
                localized: "mais de \(hits) resultados",
                comment: "Resumo da busca quando a lista foi cortada: o valor é a quantidade de resultados")
            : String(localized: "\(hits) resultados", comment: "Resumo da busca: o valor é a quantidade de resultados")
        let boardsText = String(localized: "\(boards) murais", comment: "Resumo da busca: o valor é a quantidade de murais com resultados")
        return String(
            localized: "\(hitsText) em \(boardsText)",
            comment:
                "Resumo da busca: o primeiro valor é a quantidade de resultados (ex.: 12 resultados), o segundo a de murais (ex.: 3 murais)"
        )
    }
}
