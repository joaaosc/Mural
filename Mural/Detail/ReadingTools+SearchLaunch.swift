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

    /// Liga a busca interna no termo da nota que a busca de conteúdo abriu: o primeiro achado fica selecionado e a página rola até
    /// ele. Espera a nota entrar na página; passado o prazo, desiste sem fazer nada.
    ///
    /// O painel abre antes e a busca roda depois que ele assenta: a página muda de largura enquanto o painel entra, e o texto
    /// quebra de outro jeito, então rolar antes erraria o lugar do achado.
    func startNoteSearch(for term: String, timeout: Duration = .seconds(10)) async {
        let deadline = ContinuousClock.now + timeout
        while !isNote {
            guard ContinuousClock.now < deadline else { return }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
        beginSearch()
        do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
        guard isNote else { return }
        search(for: term)
    }
}
