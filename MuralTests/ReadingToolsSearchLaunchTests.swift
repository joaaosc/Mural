import Foundation
import Testing

@testable import Mural

/// Comandos de mentira do `PDFView`: guardam o que as ferramentas de leitura pediram.
@MainActor
private final class LaunchRecorder {
    var visitedPages: [Int] = []
    var searches: [String] = []
    var shownResults: [Int] = []

    var commands: PDFReadingCommands {
        PDFReadingCommands(
            goToPage: { [self] in visitedPages.append($0) },
            search: { [self] in searches.append($0) },
            cancelSearch: {},
            showResult: { [self] in shownResults.append($0) })
    }
}

private final class LaunchOwner {}

/// A busca interna do PDF ligada por um resultado da busca de conteúdo: página preferida e espera pelo documento.
@MainActor
@Suite("Busca interna do PDF a partir de um resultado")
struct ReadingToolsSearchLaunchTests {
    private func hit(_ id: Int, page: Int) -> PDFSearchHit {
        PDFSearchHit(id: id, pageIndex: page, pageLabel: "\(page + 1)", snippet: "trecho \(id)")
    }

    private func attachedTools(restoring: Bool = false) -> (ReadingTools, LaunchRecorder, LaunchOwner) {
        let tools = ReadingTools()
        let recorder = LaunchRecorder()
        let owner = LaunchOwner()
        tools.attachPDF(recorder.commands, owner: owner)
        tools.setDocument(pageCount: 10)
        tools.setRestoring(restoring)
        return (tools, recorder, owner)
    }

    @Test("Com página preferida, o achado escolhido é o primeiro dela, mesmo chegando depois de outros")
    func preferredPageWinsOverTheFirstResult() {
        let (tools, recorder, owner) = attachedTools()
        _ = owner
        tools.search(for: "garantia", preferringPage: 4)

        tools.searchDidUpdate(hits: [hit(0, page: 1), hit(1, page: 2)], isFinished: false, isCapped: false)
        #expect(tools.currentResult == nil)
        #expect(recorder.shownResults.isEmpty)

        tools.searchDidUpdate(
            hits: [hit(0, page: 1), hit(1, page: 2), hit(2, page: 4), hit(3, page: 4)], isFinished: false, isCapped: false)
        #expect(tools.currentResult == 2)
        #expect(recorder.shownResults == [2])

        // Mais achados depois não tiram a escolha.
        tools.searchDidUpdate(
            hits: [hit(0, page: 1), hit(1, page: 2), hit(2, page: 4), hit(3, page: 4)], isFinished: true, isCapped: false)
        #expect(recorder.shownResults == [2])
    }

    @Test("Sem achado na página preferida, no fim da busca vale o primeiro do documento")
    func fallsBackToTheFirstResultWhenTheSearchEnds() {
        let (tools, recorder, owner) = attachedTools()
        _ = owner
        tools.search(for: "garantia", preferringPage: 7)

        tools.searchDidUpdate(hits: [hit(0, page: 1)], isFinished: false, isCapped: false)
        #expect(recorder.shownResults.isEmpty)
        tools.searchDidUpdate(hits: [hit(0, page: 1)], isFinished: true, isCapped: false)
        #expect(recorder.shownResults == [0])
    }

    @Test("Sem página preferida nada muda: o primeiro achado que chega é o escolhido")
    func withoutPreferredPageTheFirstResultIsChosen() {
        let (tools, recorder, owner) = attachedTools()
        _ = owner
        tools.search(for: "garantia")
        tools.searchDidUpdate(hits: [hit(0, page: 5)], isFinished: false, isCapped: false)
        #expect(recorder.shownResults == [0])
    }

    @Test("Uma busca nova esquece a página preferida da anterior")
    func newSearchForgetsThePreferredPage() {
        let (tools, recorder, owner) = attachedTools()
        _ = owner
        tools.search(for: "garantia", preferringPage: 4)
        tools.search(for: "garantias")
        tools.searchDidUpdate(hits: [hit(0, page: 1), hit(1, page: 4)], isFinished: false, isCapped: false)
        #expect(recorder.shownResults == [0])
    }

    @Test("Iniciar a busca vai à página, abre o painel na aba Busca e busca o termo na página preferida")
    func startSearchDrivesTheReadingTools() async {
        let (tools, recorder, owner) = attachedTools()
        _ = owner

        await tools.startSearch(for: "garantia", onPage: 3)

        #expect(recorder.visitedPages == [3])
        #expect(recorder.searches == ["garantia"])
        #expect(tools.isPanelOpen)
        #expect(tools.tab == .search)
        tools.searchDidUpdate(hits: [hit(0, page: 1), hit(1, page: 3)], isFinished: false, isCapped: false)
        #expect(recorder.shownResults == [1])
    }

    @Test("Espera a posição de leitura voltar antes de ir à página")
    func startSearchWaitsForTheRestoredPosition() async throws {
        let (tools, recorder, owner) = attachedTools(restoring: true)
        _ = owner
        let launch = Task { await tools.startSearch(for: "garantia", onPage: 2) }

        try await Task.sleep(for: .milliseconds(200))
        #expect(recorder.visitedPages.isEmpty)
        tools.setRestoring(false)
        await launch.value

        #expect(recorder.visitedPages == [2])
        #expect(recorder.searches == ["garantia"])
    }

    @Test("Se o documento não abre dentro do prazo, desiste sem fazer nada")
    func startSearchGivesUpWithoutADocument() async {
        let tools = ReadingTools()

        await tools.startSearch(for: "garantia", onPage: 2, timeout: .milliseconds(120))

        #expect(!tools.isPanelOpen)
        #expect(tools.query.isEmpty)
    }
}
