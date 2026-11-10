import AppKit
import MuralBook
import WebKit

/// Decide cada navegação do leitor de livros. A regra está em `BookNavigationPolicy` (pacote); aqui ela é ligada ao WebKit.
///
/// Toda navegação sai com o script do conteúdo desligado (a configuração da página já começa assim; repetir aqui vale para
/// qualquer navegação que o WebKit crie). Link da web ou de e-mail clicado abre no sistema, como os links dos PDFs. Dentro do
/// livro só carregam o capítulo que o leitor mandou (`expectLoad`) e o clique da pessoa num link para outro capítulo: uma
/// navegação que a própria página dispara (`<meta http-equiv="refresh">`, por exemplo, que não é script) é cancelada.
nonisolated final class BookNavigationDecider: WebPage.NavigationDeciding {
    private let server: BookSchemeHandler
    private let chapterPaths: Set<String>
    /// Caminho (no zip) do capítulo que o leitor acabou de mandar carregar; vale para UMA decisão, depois some.
    @MainActor private var expectedPath: String?

    init(server: BookSchemeHandler, chapterPaths: [String]) {
        self.server = server
        self.chapterPaths = Set(chapterPaths)
    }

    /// Avisa que a próxima navegação para `url` é do próprio leitor (carregar um capítulo).
    @MainActor
    func expectLoad(of url: URL) {
        expectedPath = server.entryPath(of: url)
    }

    @MainActor
    func decidePolicy(
        for action: WebPage.NavigationAction, preferences: inout WebPage.NavigationPreferences
    ) async -> WKNavigationActionPolicy {
        preferences.allowsContentJavaScript = false
        let url = action.request.url
        let path = url.flatMap { server.entryPath(of: $0) }
        let isExpected = path != nil && path == expectedPath
        let decision = BookNavigationPolicy.decide(
            url: url, bookHost: server.host, isLinkClick: action.navigationType == .linkActivated,
            isDownload: action.shouldPerformDownload, isExpectedLoad: isExpected,
            targetIsChapter: path.map { chapterPaths.contains($0) && server.canServeDocument(at: $0) } ?? false)
        switch decision {
        case .allow:
            if isExpected { expectedPath = nil }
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
