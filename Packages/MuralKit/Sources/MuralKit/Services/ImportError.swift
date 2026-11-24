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
    /// O EPUB está danificado, incompleto ou foge dos tetos do leitor; a mensagem diz o motivo técnico.
    case unreadableBook(String)
}

extension ImportError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .protectedBook: "Este livro tem proteção (DRM) e não pode ser adicionado ao Buvard."
        case .fixedLayoutBook: "Este livro tem páginas de layout fixo, que o Buvard ainda não sabe mostrar."
        case .unreadableBook: "Não foi possível ler este livro: o arquivo EPUB está danificado ou incompleto."
        case .fileNotFound, .unsupportedType, .emptyText: nil
        }
    }
}
