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

    /// Cada linha achatada num único `ForEach` dentro da `LazyVStack`: evita múltiplos blocos condicionais e grupos aninhados
    /// que corrompem o endereçamento por índice da pilha lazy quando os resultados mudam entre teclas.
    private enum Row: Identifiable {
        case suggestions
        case summary(String)
        case boardsHeader
        case indexedBoard(SearchHit)
        case boardName(BoardLibraryEntry)
        case groupHeader(BoardID, String)
        case cardHit(SearchHit)
        case indexing(done: Int, total: Int)
        case searching
        case empty(String)

        var id: String {
            switch self {
            case .suggestions: "suggestions"
            case .summary: "summary"
            case .boardsHeader: "section-murais"
            case .indexedBoard(let hit): "indexed-board-\(hit.id)"
            case .boardName(let entry): "board-name-\(entry.manifest.id.rawValue.uuidString)"
            case .groupHeader(let id, _): "group-\(id.rawValue.uuidString)"
            case .cardHit(let hit): "card-hit-\(hit.id)"
            case .indexing: "indexing"
            case .searching: "searching"
            case .empty: "empty"
            }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(rows) { row in
                    rowView(for: row)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .dissolvesUnderFixedBars()
    }

    /// Murais primeiro (nome que bate, vindo do índice ou, antes dele, da lista), depois os cartões por mural.
    private var rows: [Row] {
        var list: [Row] = []
        // Campo em foco e vazio, com fichas: só o que ainda falta somar, para somar outro filtro por clique.
        if isFieldFocused, search.query.isEmpty {
            list.append(.suggestions)
        }

        let results = search.results
        let indexedBoardHits = results?.groups.flatMap(\.hits).filter { $0.document.kind == .board } ?? []
        let indexedIDs = Set(indexedBoardHits.map(\.document.boardID))
        let nameOnly = search.nameMatches(in: entries).filter { !indexedIDs.contains($0.manifest.id) }
        let cardGroups = (results?.groups ?? []).compactMap { group -> (BoardID, String, [SearchHit])? in
            let cards = group.hits.filter { $0.document.kind != .board }
            return cards.isEmpty ? nil : (group.boardID, group.boardName, cards)
        }
        let hasCards = !cardGroups.isEmpty

        if let results, !results.groups.isEmpty {
            list.append(.summary(summary(results)))
        }
        if !indexedBoardHits.isEmpty || !nameOnly.isEmpty {
            list.append(.boardsHeader)
            list.append(contentsOf: indexedBoardHits.map(Row.indexedBoard))
            list.append(contentsOf: nameOnly.map(Row.boardName))
        }
        for (boardID, boardName, cards) in cardGroups {
            list.append(.groupHeader(boardID, boardName))
            list.append(contentsOf: cards.map(Row.cardHit))
        }
        if !hasCards, indexedBoardHits.isEmpty, nameOnly.isEmpty {
            if case .indexing(let done, let total) = search.phase {
                list.append(.indexing(done: done, total: total))
            } else if results == nil {
                // Entre a tecla e a resposta (150 ms de espera e a varredura): sem isto o corpo piscaria em branco.
                list.append(.searching)
            } else {
                list.append(.empty(search.query))
            }
        } else if !hasCards, case .indexing(let done, let total) = search.phase {
            list.append(.indexing(done: done, total: total))
        }
        return list
    }

    @ViewBuilder
    private func rowView(for row: Row) -> some View {
        switch row {
        case .suggestions:
            SearchSuggestionsView(search: search, isCompact: true)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        case .summary(let text):
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
                .accessibilityIdentifier("search-summary")
        case .boardsHeader:
            sectionTitle(String(localized: "Murais", comment: "Título da seção de resultados de busca com os murais cujo nome bate"))
                .accessibilityIdentifier("search-section-murais")
        case .indexedBoard(let hit):
            SearchHitRow(hit: hit)
        case .boardName(let entry):
            SearchBoardNameRow(entry: entry)
        case .groupHeader(let boardID, let boardName):
            sectionTitle(boardName)
                .accessibilityIdentifier("search-group-\(boardID.rawValue.uuidString)")
        case .cardHit(let hit):
            SearchHitRow(hit: hit)
        case .indexing(let done, let total):
            ProgressView("Indexando \(done) de \(total) murais…")
                .controlSize(.small)
                .padding(8)
                .accessibilityIdentifier("search-indexing")
        case .searching:
            ProgressView("Buscando…")
                .controlSize(.small)
                .padding(8)
                .accessibilityIdentifier("search-searching")
        case .empty(let query):
            ContentUnavailableView.search(text: query)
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
