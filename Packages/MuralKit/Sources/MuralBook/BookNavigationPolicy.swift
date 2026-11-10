import Foundation

/// O que o leitor faz com cada navegação pedida dentro de um livro. Segunda camada do bloqueio (a primeira é o script do livro
/// desligado): dentro do esquema do livro aberto só carrega o capítulo que o próprio leitor mandou carregar e o clique da pessoa
/// num link para outro capítulo (um `<meta http-equiv="refresh">` do livro, que não é script, não recarrega nada); um link
/// `http(s)` ou `mailto` clicado pela pessoa vai para o sistema, como os links dos PDFs; o resto (outro livro, `file:`,
/// `javascript:`, download, navegação que a página fez sozinha) é descartado.
public enum BookNavigationPolicy {
    public enum Decision: Equatable, Sendable {
        case allow
        case openExternally(URL)
        case cancel
    }

    /// - Parameters:
    ///   - isExpectedLoad: é o capítulo que o próprio leitor acabou de mandar carregar (vale uma vez).
    ///   - targetIsChapter: o endereço aponta para um capítulo que o leitor sabe mostrar e medir (um link para imagem, folha de
    ///     estilo ou item fora da ordem de leitura mediria outro documento e gravaria a posição errada).
    public static func decide(
        url: URL?, bookHost: String, isLinkClick: Bool, isDownload: Bool, isExpectedLoad: Bool, targetIsChapter: Bool
    ) -> Decision {
        guard let url, !isDownload, let scheme = url.scheme?.lowercased() else { return .cancel }
        if scheme == BookSchemeHandler.scheme {
            guard url.host?.lowercased() == bookHost.lowercased() else { return .cancel }
            return isExpectedLoad || (isLinkClick && targetIsChapter) ? .allow : .cancel
        }
        guard isLinkClick else { return .cancel }
        switch scheme {
        case "http", "https":
            guard let host = url.host, !host.isEmpty else { return .cancel }
            return .openExternally(url)
        case "mailto":
            return .openExternally(url)
        default:
            return .cancel
        }
    }
}
