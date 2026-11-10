import MuralKit
import SwiftUI

/// A página do livro de arquivo (`ItemKind.book`) até o leitor chegar: a capa grande, o título, o autor (lido do EPUB) e o botão
/// "Abrir no Livros", que entrega o arquivo ao app Livros.
struct BookFilePage: View {
    let item: BoardItem
    let model: BoardModel

    @State private var author: String?

    private var fileURL: URL? { model.fileURL(for: item) }

    var body: some View {
        VStack(spacing: 14) {
            if let fileURL {
                LoadedBookCover(title: item.title, author: author, origin: .file(fileURL), width: 200)
            }
            Text(item.title)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .lineLimit(3)
            if let author {
                Text(author).foregroundStyle(.secondary).lineLimit(2)
            }
            Button("Abrir no Livros", action: open)
                .disabled(fileURL == nil)
                .accessibilityIdentifier("book-open-in-books")
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 110)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: fileURL) {
            guard let fileURL else { return }
            author = await Self.author(at: fileURL)
        }
    }

    /// Abrir o zip e ler o OPF fica fora do ator principal.
    @concurrent private nonisolated static func author(at url: URL) async -> String? {
        BookFileInfo.read(at: url)?.author
    }

    private func open() {
        guard let fileURL, BooksOpener.openFile(fileURL) else {
            model.lastError = "Não foi possível abrir este livro no Livros."
            return
        }
    }
}
