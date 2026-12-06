import AppKit
import SwiftUI

/// O livro que o leitor não mostra: com DRM ou de layout fixo (capa, título e "Abrir no Livros"), ou o arquivo que não pôde ser
/// lido ("Mostrar no Finder"). Nunca uma página em branco.
struct BookNoticeView: View {
    enum Reason: Equatable {
        case protected
        case fixedLayout
        case unreadable
    }

    let reason: Reason
    let title: String
    var author: String?
    var cover: CGImage?
    let fileURL: URL?

    var body: some View {
        VStack(spacing: 16) {
            if reason == .unreadable {
                Image(systemName: "book.closed")
                    .font(.system(size: 48))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else {
                BookCoverView(title: title, author: author, cover: cover.map { Image(decorative: $0, scale: 2) })
            }
            VStack(spacing: 8) {
                Text(title)
                    .font(.title2.weight(.semibold))
                Text(message)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 420)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title). \(message)")
            .accessibilityIdentifier("book-notice")
            if let fileURL {
                Button(reason == .unreadable ? "Mostrar no Finder" : "Abrir no Livros") { act(on: fileURL) }
                    .accessibilityIdentifier("book-notice-action")
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var message: String {
        switch reason {
        case .protected:
            String(
                localized: "Este livro tem proteção contra cópia. O Buvard não abre livros protegidos; o app Livros abre.",
                comment: "Aviso ao abrir um livro protegido. Livros é o app da Apple: use o nome dele no seu idioma.")
        case .fixedLayout:
            String(
                localized: "Este livro tem páginas de layout fixo, que o leitor do Buvard não mostra. O app Livros mostra.",
                comment: "Aviso ao abrir um livro de layout fixo. Livros é o app da Apple: use o nome dele no seu idioma.")
        case .unreadable:
            String(localized: "O arquivo deste livro não pôde ser lido.", comment: "Aviso ao abrir um livro cujo arquivo não abre")
        }
    }

    private func act(on url: URL) {
        guard reason != .unreadable else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        // O arquivo do cartão, entregue ao Livros (que guarda uma cópia na biblioteca dele); sem o Livros, ao app padrão.
        BooksOpener.openFile(url)
    }
}
