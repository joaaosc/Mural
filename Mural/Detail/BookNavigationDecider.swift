import AppKit
import MuralBook
import WebKit

/// Decide cada navegação do leitor de livros. A regra está em `BookNavigationPolicy` (pacote); aqui ela é ligada ao WebKit.
///
/// Toda navegação sai com o script do conteúdo desligado (a configuração da página já começa assim; repetir aqui vale para
/// qualquer navegação que o WebKit crie). Link da web ou de e-mail clicado abre no sistema, como os links dos PDFs.
nonisolated final class BookNavigationDecider: WebPage.NavigationDeciding {
    private let host: String

    init(host: String) {
        self.host = host
    }

    @MainActor
    func decidePolicy(
        for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences
    ) async -> WKNavigationActionPolicy {
        preferences.allowsContentJavaScript = false
        let decision = BookNavigationPolicy.decide(
            url: action.request.url, bookHost: host, isLinkClick: action.navigationType == .linkActivated,
            isDownload: action.shouldPerformDownload)
        switch decision {
        case .allow:
            return .allow
        case .openExternally(let url):
            NSWorkspace.shared.open(url)
            return .cancel
        case .cancel:
            return .cancel
        }
    }

    /// O livro não baixa nada: resposta que o WebKit não sabe mostrar é descartada.
    @MainActor
    func decidePolicy(for response: WebPage.NavigationResponse) async -> WKNavigationResponsePolicy {
        response.canShowMimeType ? .allow : .cancel
    }
}
