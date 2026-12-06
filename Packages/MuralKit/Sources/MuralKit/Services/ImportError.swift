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
        case .protectedBook:
            String(
                localized: "Este livro tem proteção (DRM) e não pode ser adicionado ao Buvard.", bundle: #bundle,
                comment: "Erro ao importar um livro EPUB com proteção contra cópia (DRM).")
        case .fixedLayoutBook:
            String(
                localized: "Este livro tem páginas de layout fixo, que o Buvard ainda não sabe mostrar.", bundle: #bundle,
                comment: "Erro ao importar um livro EPUB cujas páginas têm layout fixo, que o leitor de texto do app não mostra.")
        case .unreadableBook(let detail):
            ErrorMessage.fixedMessage(
                String(
                    localized: "Não foi possível ler este livro: o arquivo EPUB está danificado ou incompleto.", bundle: #bundle,
                    comment: "Erro ao importar um livro EPUB danificado."), logging: detail)
        case .fileNotFound(let url):
            ErrorMessage.fixedMessage(
                String(
                    localized: "O arquivo “\(url.lastPathComponent)” não foi encontrado.", bundle: #bundle,
                    comment: "Erro ao importar: o arquivo escolhido não existe mais. O valor é o nome do arquivo."), logging: url.path)
        case .unsupportedType(let type):
            ErrorMessage.fixedMessage(
                String(
                    localized: "Este tipo de arquivo não pode ser adicionado ao Buvard.", bundle: #bundle,
                    comment: "Erro ao importar: o tipo de arquivo não vira cartão."), logging: type)
        case .emptyText:
            String(
                localized: "O conteúdo escolhido está vazio.", bundle: #bundle,
                comment: "Erro ao importar: o texto ou arquivo escolhido não tem conteúdo.")
        }
    }
}
