import Foundation

/// Liga o leitor de livros (`BookPageController`) ao painel de leitura (`ReadingTools`): entrega ao painel o sumário, o capítulo
/// em que a leitura está e os comandos de ir a um capítulo e de buscar no texto; o painel devolve o que a pessoa escolheu.
///
/// Uma ponte por livro aberto, criada quando o livro termina de abrir e desfeita quando a página fecha (`detach`).
@MainActor
final class BookReadingBridge {
    private let controller: BookPageController
    private let tools: ReadingTools
    /// A busca em andamento e os achados que ela já entregou (a fração de cada um fica aqui, o painel só conhece o trecho).
    private var searchTask: Task<Void, Never>?
    private var hits: [BookSearchHit] = []
    /// O texto da busca em andamento: o achado escolhido é realçado no capítulo com ele.
    private var query = ""
    /// Sobe a cada busca; uma resposta atrasada de uma busca antiga (outro texto) é ignorada.
    private var generation = 0

    init(controller: BookPageController, tools: ReadingTools) {
        self.controller = controller
        self.tools = tools
    }

    func attach() {
        tools.attachBook(
            BookReadingCommands(
                goToChapter: { [weak self] chapter, fragment in self?.controller.go(toChapter: chapter, fragment: fragment) },
                search: { [weak self] text in self?.search(text) },
                cancelSearch: { [weak self] in self?.cancelSearch() },
                showResult: { [weak self] index in self?.show(index) }),
            owner: self)
        tools.setBook(outline: controller.outline, chapterCount: controller.chapterCount)
        tools.setBookChapter(controller.chapterIndex)
    }

    func detach() {
        cancelSearch()
        tools.detachBook(owner: self)
    }

    /// A leitura chegou a outro capítulo: o sumário marca a linha dele.
    func chapterDidChange() {
        tools.setBookChapter(controller.chapterIndex)
    }

    // MARK: Busca

    private func search(_ text: String) {
        cancelSearch()
        query = text
        guard let engine = controller.textSearch else {
            tools.searchDidUpdate(hits: [], isFinished: true, isCapped: false)
            return
        }
        let mine = generation
        searchTask = Task { [weak self] in
            await engine.search(for: text) { [weak self] progress in
                guard let self, self.generation == mine else { return }
                self.hits = progress.hits
                self.tools.searchDidUpdate(
                    hits: progress.hits.map(\.panelHit), isFinished: progress.isFinished, isCapped: progress.isCapped)
            }
        }
    }

    private func cancelSearch() {
        generation += 1
        searchTask?.cancel()
        searchTask = nil
        hits = []
        query = ""
        controller.clearMatchHighlight()
    }

    /// Escolher um achado leva o livro ao capítulo dele e à página que a fração do texto indica (aproximada).
    private func show(_ index: Int) {
        guard hits.indices.contains(index) else { return }
        let hit = hits[index]
        controller.go(toChapter: hit.chapterIndex, fraction: hit.fraction, highlighting: query)
    }
}
