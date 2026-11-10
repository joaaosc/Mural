import Foundation
import MuralKit

extension BoardWindowSession {
    /// Cria o cartão de um livro da loja do Livros, na pasta e no ponto de quando a folha de busca abriu, com uma entrada de
    /// desfazer só (`importAppLinks`). A capa o cartão busca sozinho pelo molde guardado; sem rede ele fica com a capa de tecido.
    /// - Returns: a mensagem de erro para a folha mostrar, ou `nil` quando o cartão foi criado.
    func addBook(_ book: BookSearchResult, into folderID: UUID?, at anchor: BoardPoint?) -> String? {
        addAppLink(draft: book.appLinkDraft, into: folderID, at: anchor)
    }
}
