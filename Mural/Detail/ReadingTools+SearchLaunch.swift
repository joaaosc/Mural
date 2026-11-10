import Foundation

extension ReadingTools {
    /// Leva o PDF aberto à página e liga a busca interna no termo, com o primeiro achado escolhido na própria página: é o que
    /// acontece ao abrir um resultado da busca de conteúdo que veio do texto de um PDF.
    ///
    /// Espera o documento abrir e a posição de leitura gravada voltar (antes disso `goToPage` seria desfeito pela restauração e a
    /// busca nem teria `PDFView` para rodar). Passado o prazo, desiste sem fazer nada.
    func startSearch(for term: String, onPage pageIndex: Int, timeout: Duration = .seconds(10)) async {
        let deadline = ContinuousClock.now + timeout
        while !(hasDocument && !isRestoringPosition) {
            guard ContinuousClock.now < deadline else { return }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
        goToPage(pageIndex)
        beginSearch()
        search(for: term, preferringPage: pageIndex)
    }
}
