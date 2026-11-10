import AppKit
import MuralKit

/// Abre a página de um livro pelo sistema (no app Livros, se ele assumir o link; senão, no navegador), como os cartões de app
/// fazem. Só entrega um link `https` de `books.apple.com` que a política de links externos aceita.
@MainActor
enum BooksOpener {
    /// - Returns: `false` se o endereço foi recusado (não é uma página do Livros) ou o sistema não o abriu.
    @discardableResult
    static func open(_ url: URL) -> Bool {
        guard BookSearchDecoder.isBooksStoreURL(url), ExternalURLPolicy.allowsOpening(url) else { return false }
        return NSWorkspace.shared.open(url)
    }

    /// Entrega o arquivo `.epub` de um livro do mural ao app Livros (ou, sem ele neste Mac, ao app padrão do sistema).
    /// - Returns: `false` se o endereço não é de um arquivo ou o sistema recusou abrir.
    @discardableResult
    static func openFile(_ url: URL, catalog: AppleAppCatalog = .shared) -> Bool {
        guard url.isFileURL else { return false }
        guard let books = catalog.installedURL(for: .books) else { return NSWorkspace.shared.open(url) }
        NSWorkspace.shared.open([url], withApplicationAt: books, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
