import Foundation

/// Falhas ao transformar conteúdo colado ou arrastado em cartão.
public enum ImportError: Error, Equatable, Sendable {
    case fileNotFound(URL)
    case unsupportedType(String)
    case emptyText
    /// O EPUB tem DRM (`EpubPackage.isProtected`): o texto não pode ser lido.
    case protectedBook
    /// O EPUB tem páginas de layout fixo (`EpubPackage.isFixedLayout`), que o leitor de texto corrido não mostra.
    case fixedLayoutBook
    /// O EPUB está danificado, incompleto ou foge dos tetos do leitor; o detalhe técnico fica no log privado.
    case unreadableBook(String)
}

extension ImportError: PortugueseLocalizedError {
    public var errorDescription: String? {
        switch self {
        case .protectedBook: "Este livro tem proteção (DRM) e não pode ser adicionado ao Buvard."
        case .fixedLayoutBook: "Este livro tem páginas de layout fixo, que o Buvard ainda não sabe mostrar."
        case .unreadableBook(let detail):
            ErrorMessage.fixedMessage("Não foi possível ler este livro: o arquivo EPUB está danificado ou incompleto.", logging: detail)
        case .fileNotFound(let url):
            ErrorMessage.fixedMessage("O arquivo escolhido não foi encontrado.", logging: url.path)
        case .unsupportedType(let type):
            ErrorMessage.fixedMessage("Este tipo de arquivo não pode ser adicionado ao Buvard.", logging: type)
        case .emptyText: "O conteúdo escolhido está vazio."
        }
    }
}
