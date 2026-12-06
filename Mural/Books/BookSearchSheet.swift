import SwiftUI

/// Folha de busca de livros na loja do Livros: resultados à esquerda, prévia do escolhido (capa dura, dados e descrição) à
/// direita. Não cria cartão: devolve o livro escolhido por `onAdd`.
struct BookSearchSheet: View {
    /// Recebe o livro escolhido. Devolve uma mensagem de erro, ou `nil` quando deu certo (a folha então fecha).
    let onAdd: (BookSearchResult) -> String?
    var provider: any BookSearchProviding = ITunesBookSearch()
    var artwork: any MusicArtworkFetching = SystemMusicArtworkFetcher()

    /// Criado uma vez: o modelo guarda a busca em andamento, e uma reavaliação do pai não pode recriá-lo.
    @State private var model: BookSearchModel?

    var body: some View {
        ZStack {
            if let model {
                BookSearchContent(model: model, artwork: artwork, onAdd: onAdd)
            } else {
                Color.clear.onAppear { model = BookSearchModel(provider: provider) }
            }
        }
        .integrationSheetSize(minWidth: 640, idealWidth: 700)
    }
}

private struct BookSearchContent: View {
    @Bindable var model: BookSearchModel
    let artwork: any MusicArtworkFetching
    let onAdd: (BookSearchResult) -> String?

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var isAdding = false
    @FocusState private var isListFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            IntegrationSheetHeader(
                symbol: "books.vertical",
                title: String(
                    localized: "Adicionar do app Livros",
                    comment: "Título da folha de busca de livros. Livros é o app da Apple: use o nome dele no seu idioma."),
                subtitle: String(
                    localized: "Busque um livro e veja a capa antes de adicionar.", comment: "Subtítulo da folha de busca de livros"))
            Divider()
            HStack(spacing: 0) {
                // A coluna de busca acompanha a folha: parte de 260 pt e cresce até 380 pt; o resto vai para a capa.
                searchColumn.frame(minWidth: 260, idealWidth: 260, maxWidth: 380)
                Divider()
                preview.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message = errorMessage ?? model.statusMessage {
                ErrorMessageLabel(message)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("book-search-error")
            }
            Divider()
            IntegrationSheetFooter(
                addTitle: String(localized: "Adicionar", comment: "Botão que adiciona o livro escolhido ao mural"),
                addID: "book-search-add",
                canAdd: model.selected != nil, onCancel: { dismiss() },
                onAdd: { if let book = model.selected { add(book) } })
        }
        .onChange(of: model.selectedID) { errorMessage = nil }
        .onChange(of: model.statusMessage) { _, message in
            if let message { AccessibilityNotification.Announcement(message).post() }
        }
        .onDisappear { model.stop() }
    }

    // MARK: Busca

    private var searchColumn: some View {
        VStack(spacing: 0) {
            IntegrationSearchField(
                prompt: String(localized: "Buscar livro", comment: "Campo de busca da folha de livros"), text: $model.query,
                identifier: "book-search-field",
                onSubmit: { if let book = model.returnPressed() { add(book) } },
                onDownArrow: {
                    guard let first = model.results.first else { return .ignored }
                    if model.selectedID == nil { model.selectedID = first.id }
                    isListFocused = true
                    return .handled
                })
            resultList
        }
    }

    @ViewBuilder
    private var resultList: some View {
        if model.results.isEmpty {
            switch model.phase {
            case .empty:
                ContentUnavailableView.search(text: model.query)
            case .searching:
                ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                // O erro já aparece embaixo; "Digite para ver resultados" ao lado dele confundiria.
                Color.clear
            case .idle, .results:
                ContentUnavailableView(
                    "Busque um livro", systemImage: "books.vertical", description: Text("Digite o título ou o autor."))
            }
        } else {
            List(selection: $model.selectedID) {
                ForEach(Array(model.results.enumerated()), id: \.element.id) { index, book in
                    BookResultRow(book: book, artwork: artwork)
                        .accessibilityIdentifier("book-search-row-\(index)")
                }
            }
            .focused($isListFocused)
            .contextMenu(forSelectionType: BookSearchResult.ID.self) { _ in
            } primaryAction: { ids in
                // Duplo clique e Return numa linha: escolhe e adiciona (todos os dados já vieram na lista).
                model.selectedID = ids.first
                if let book = model.selected { add(book) }
            }
            .accessibilityIdentifier("book-search-list")
        }
    }

    // MARK: Prévia

    @ViewBuilder
    private var preview: some View {
        if let book = model.selected {
            BookPreview(book: book, artwork: artwork, onOpen: { open(book) })
                .id(book.id)
        } else {
            Text("Escolha um livro")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Ações

    private func add(_ book: BookSearchResult) {
        // Return no campo, duplo clique e o botão padrão podem disparar juntos: só o primeiro vale.
        guard !isAdding else { return }
        isAdding = true
        if let message = onAdd(book) {
            isAdding = false
            errorMessage = message
            AccessibilityNotification.Announcement(message).post()
        } else {
            dismiss()
        }
    }

    private func open(_ book: BookSearchResult) {
        guard !BooksOpener.open(book.storeURL) else { return }
        let message = String(
            localized: "Não foi possível abrir este livro no Livros.",
            comment: "Erro ao abrir o livro na loja. Livros é o app da Apple: use o nome dele no seu idioma.")
        errorMessage = message
        AccessibilityNotification.Announcement(message).post()
    }
}

private struct BookResultRow: View {
    let book: BookSearchResult
    let artwork: any MusicArtworkFetching

    var body: some View {
        HStack(spacing: 10) {
            RemoteBookCover(book: book, size: .thumbnail, width: 34, showsShadow: false, fetcher: artwork)
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title).lineLimit(2)
                if let author = book.author {
                    Text(author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(book.author.map { "\(book.title), \($0)" } ?? book.title)
    }
}

/// A capa dura grande, os dados do livro e o começo da descrição.
private struct BookPreview: View {
    let book: BookSearchResult
    let artwork: any MusicArtworkFetching
    let onOpen: () -> Void

    /// Gênero e ano numa linha só. O ano vai como texto: `Text("\(2012)")` o escreveria com separador de milhar ("2.012").
    private var details: String? {
        let parts = [book.genres.first, book.releaseYear.map { String($0) }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 18) {
                RemoteBookCover(book: book, size: .large, width: 150, fetcher: artwork)
                VStack(alignment: .leading, spacing: 6) {
                    Text(book.title)
                        .font(.system(.title3, design: .serif, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if let author = book.author {
                        Text(author).foregroundStyle(.secondary)
                    }
                    if let details {
                        Text(details).font(.callout).foregroundStyle(.secondary)
                    }
                    if let summary = book.summary {
                        Text(summary).font(.callout).lineLimit(6).padding(.top, 4)
                    }
                    Button("Abrir no Livros…", action: onOpen)
                        .padding(.top, 8)
                        .accessibilityIdentifier("book-search-open")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
    }
}

#if DEBUG
#Preview("Folha de livros") {
    BookSearchSheet(onAdd: { _ in nil }, provider: FakeBookSearch(), artwork: FixtureMusicArtworkFetcher())
}
#endif
