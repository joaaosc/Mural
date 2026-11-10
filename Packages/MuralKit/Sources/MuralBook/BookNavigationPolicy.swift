import Foundation

/// O que o leitor faz com cada navegação pedida dentro de um livro. Segunda camada do bloqueio (a primeira é o script do livro
/// desligado): só o esquema do livro aberto carrega na página; um link `http(s)` ou `mailto` clicado pela pessoa vai para o
/// sistema, como os links dos PDFs; o resto (outro livro, `file:`, `javascript:`, download, navegação que a página fez sozinha)
/// é descartado.
public enum BookNavigationPolicy {
    public enum Decision: Equatable, Sendable {
        case allow
        case openExternally(URL)
        case cancel
    }

    public static func decide(url: URL?, bookHost: String, isLinkClick: Bool, isDownload: Bool) -> Decision {
        guard let url, !isDownload, let scheme = url.scheme?.lowercased() else { return .cancel }
        if scheme == BookSchemeHandler.scheme {
            return url.host?.lowercased() == bookHost.lowercased() ? .allow : .cancel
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
