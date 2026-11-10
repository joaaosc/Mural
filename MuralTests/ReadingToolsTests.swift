import Foundation
import Testing

@testable import Mural

/// Comandos de mentira: guardam o que o painel pediu ao `PDFView`.
@MainActor
private final class ReadingRecorder {
    var visitedPages: [Int] = []
    var searches: [String] = []
    var cancelCount = 0
    var shownResults: [Int] = []

    var commands: PDFReadingCommands {
        PDFReadingCommands(
            goToPage: { [self] in visitedPages.append($0) },
            search: { [self] in searches.append($0) },
            cancelSearch: { [self] in cancelCount += 1 },
            showResult: { [self] in shownResults.append($0) })
    }
}

/// Dono de mentira dos comandos (o `PDFKitView.Coordinator`).
private final class ReadingOwner {}

/// As ferramentas de leitura da página de PDF: painel, páginas, busca e a ligação com o `PDFView`.
@MainActor
@Suite("Ferramentas de leitura do PDF")
struct ReadingToolsTests {
    private func hits(_ count: Int) -> [PDFSearchHit] {
        (0..<count).map { PDFSearchHit(id: $0, pageIndex: $0 % 3, pageLabel: "\($0 % 3 + 1)", snippet: "trecho \($0)") }
    }

    /// Ferramentas já ligadas a um documento de 3 páginas; o dono fica vivo junto com elas.
    private func attachedTools() -> (tools: ReadingTools, recorder: ReadingRecorder, owner: ReadingOwner) {
        let tools = ReadingTools()
        let recorder = ReadingRecorder()
        let owner = ReadingOwner()
        tools.attachPDF(recorder.commands, owner: owner)
        tools.setDocument(pageCount: 3)
        return (tools, recorder, owner)
    }

    @Test("O painel abre e fecha pelo botão e pelo menu")
    func panelToggles() {
        let tools = ReadingTools()
        #expect(!tools.isPanelOpen)
        tools.togglePanel()
        #expect(tools.isPanelOpen)
        tools.togglePanel()
        #expect(!tools.isPanelOpen)
    }

    @Test("Trocar de página fecha o painel e não apaga o que o documento já entregou")
    func resetClosesThePanelOnly() {
        let tools = ReadingTools()
        tools.setDocument(pageCount: 3)
        tools.open()
        tools.reset()
        #expect(!tools.isPanelOpen)
        #expect(tools.pageCount == 3)
    }

    @Test("Clicar numa página leva o PDF até ela, e índice fora do documento é ignorado")
    func goToPageUsesTheAttachedCommands() {
        let tools = ReadingTools()
        let recorder = ReadingRecorder()
        let owner = ReadingOwner()
        tools.attachPDF(recorder.commands, owner: owner)
        tools.setDocument(pageCount: 3)
        #expect(tools.hasDocument)
        tools.goToPage(2)
        tools.goToPage(3)
        tools.goToPage(-1)
        #expect(recorder.visitedPages == [2])
    }

    @Test("O sumário chega com o documento; sem páginas ele não vale, e a saída do dono o limpa")
    func outlineFollowsTheDocument() {
        let tools = ReadingTools()
        let owner = ReadingOwner()
        tools.attachPDF(ReadingRecorder().commands, owner: owner)
        let entries = [
            PDFOutlineEntry(id: 0, title: "Capítulo 1", level: 0, pageIndex: 0),
            PDFOutlineEntry(id: 1, title: "Seção 1.1", level: 1, pageIndex: 1),
        ]
        tools.setDocument(outline: entries, pageCount: 3)
        #expect(tools.outline == entries)
        tools.setDocument(outline: entries, pageCount: 0)
        #expect(tools.outline.isEmpty, "documento que não abriu não tem sumário")
        tools.setDocument(outline: entries, pageCount: 3)
        tools.detachPDF(owner: owner)
        #expect(tools.outline.isEmpty)
        #expect(tools.pageCount == 0)
    }

    @Test("A saída de um PDF antigo não apaga os comandos do novo; a do dono limpa tudo")
    func detachOnlyByTheOwner() {
        let tools = ReadingTools()
        let recorder = ReadingRecorder()
        let old = ReadingOwner()
        let current = ReadingOwner()
        tools.attachPDF(recorder.commands, owner: current)
        tools.setDocument(pageCount: 2)
        tools.detachPDF(owner: old)
        tools.goToPage(1)
        #expect(recorder.visitedPages == [1])
        tools.detachPDF(owner: current)
        #expect(tools.pageCount == 0)
        #expect(!tools.hasDocument)
        tools.goToPage(0)
        #expect(recorder.visitedPages == [1])
    }

    @Test("Trocar entre uma e duas páginas só vale com o documento aberto e a posição restaurada")
    func twoPagesToggleNeedsDocumentAndRestoredPosition() {
        let tools = ReadingTools()
        #expect(ReadingTools.twoPagesKey == "pdfTwoPages")
        #expect(!tools.canToggleTwoPages)
        tools.setDocument(pageCount: 3)
        #expect(!tools.canToggleTwoPages, "a restauração da posição ainda não terminou")
        tools.setRestoring(false)
        #expect(tools.canToggleTwoPages)
        tools.setRestoring(true)
        #expect(!tools.canToggleTwoPages)
        tools.setRestoring(false)
        tools.setDocument(pageCount: 0)
        #expect(!tools.canToggleTwoPages, "sem documento não há o que trocar")
    }

    // MARK: Busca

    @Test("⌘F abre o painel na aba Busca e pede o foco do campo a cada vez")
    func beginSearchOpensTheSearchTab() {
        let (tools, _, _) = attachedTools()
        #expect(tools.tab == .outline)
        tools.beginSearch()
        #expect(tools.isPanelOpen)
        #expect(tools.tab == .search)
        #expect(tools.searchFocusRequest == 1)
        tools.beginSearch()
        #expect(tools.searchFocusRequest == 2)
    }

    @Test("Buscar manda o termo sem espaços nas pontas; texto vazio só cancela")
    func searchSendsTheTrimmedTerm() {
        let (tools, recorder, _) = attachedTools()
        tools.search(for: "  mural ")
        #expect(recorder.searches == ["mural"])
        #expect(tools.query == "  mural ")
        #expect(tools.searchPhase == .searching)
        #expect(tools.searchSummary == "Buscando…")
        tools.search(for: "   ")
        #expect(recorder.searches == ["mural"])
        #expect(recorder.cancelCount == 1)
        #expect(tools.searchPhase == .idle)
        #expect(tools.searchSummary.isEmpty)
    }

    @Test("Os achados chegam aos poucos: o primeiro vira o atual e o contador diz 'N de M'")
    func resultsArriveAndCounterFollows() {
        let (tools, recorder, _) = attachedTools()
        tools.search(for: "a")
        tools.searchDidUpdate(hits: hits(2), isFinished: false, isCapped: false)
        #expect(tools.currentResult == 0)
        #expect(recorder.shownResults == [0])
        #expect(tools.searchSummary == "1 de 2")
        tools.searchDidUpdate(hits: hits(12), isFinished: true, isCapped: false)
        #expect(recorder.shownResults == [0], "o atual não pula quando chegam mais achados")
        #expect(tools.searchPhase == .finished)
        tools.selectResult(2)
        #expect(tools.searchSummary == "3 de 12")
        #expect(recorder.shownResults == [0, 2])
    }

    @Test("Sem achado o contador diz 'Nenhum resultado'; no teto ele ganha o '+'")
    func counterForEmptyAndCappedResults() {
        let (tools, _, _) = attachedTools()
        tools.search(for: "zzz")
        tools.searchDidUpdate(hits: [], isFinished: true, isCapped: false)
        #expect(tools.searchSummary == "Nenhum resultado")
        tools.search(for: "a")
        tools.searchDidUpdate(hits: hits(500), isFinished: true, isCapped: true)
        #expect(tools.searchSummary == "1 de 500+")
    }

    @Test("Próximo e anterior dão a volta nas pontas")
    func nextAndPreviousWrapAround() {
        let (tools, recorder, _) = attachedTools()
        tools.search(for: "a")
        tools.searchDidUpdate(hits: hits(3), isFinished: true, isCapped: false)
        tools.nextResult()
        tools.nextResult()
        #expect(tools.currentResult == 2)
        tools.nextResult()
        #expect(tools.currentResult == 0, "depois do último volta ao primeiro")
        tools.previousResult()
        #expect(tools.currentResult == 2, "antes do primeiro vai ao último")
        tools.previousResult()
        #expect(tools.currentResult == 1)
        #expect(recorder.shownResults == [0, 1, 2, 0, 2, 1])
    }

    @Test("Sem achados, próximo e anterior não fazem nada")
    func stepWithoutResultsDoesNothing() {
        let (tools, recorder, _) = attachedTools()
        tools.nextResult()
        tools.previousResult()
        #expect(tools.currentResult == nil)
        #expect(recorder.shownResults.isEmpty)
        #expect(!tools.hasResults)
    }

    @Test("Aviso tardio de uma busca já cancelada é ignorado")
    func lateUpdateAfterCancelIsIgnored() {
        let (tools, recorder, _) = attachedTools()
        tools.search(for: "a")
        tools.search(for: "")
        tools.searchDidUpdate(hits: hits(3), isFinished: true, isCapped: false)
        #expect(tools.results.isEmpty)
        #expect(tools.currentResult == nil)
        #expect(recorder.shownResults.isEmpty)
    }

    @Test("Fechar o painel cancela a busca e limpa texto, achados e contador")
    func closingClearsTheSearch() {
        let (tools, recorder, _) = attachedTools()
        tools.beginSearch()
        tools.search(for: "a")
        tools.searchDidUpdate(hits: hits(3), isFinished: true, isCapped: false)
        let cancelsBefore = recorder.cancelCount
        tools.close()
        #expect(!tools.isPanelOpen)
        #expect(tools.query.isEmpty)
        #expect(tools.results.isEmpty)
        #expect(tools.currentResult == nil)
        #expect(tools.searchPhase == .idle)
        #expect(recorder.cancelCount == cancelsBefore + 1)
        tools.reset()
        #expect(tools.tab == .outline, "trocar de página volta à aba do sumário")
    }

    @Test("Esc no campo limpa o texto; com o campo vazio, fecha o painel")
    func escapeClearsThenCloses() {
        let (tools, _, _) = attachedTools()
        tools.beginSearch()
        tools.search(for: "texto")
        tools.dismissSearch()
        #expect(tools.query.isEmpty)
        #expect(tools.isPanelOpen)
        tools.dismissSearch()
        #expect(!tools.isPanelOpen)
    }

    @Test("Documento que saiu leva a busca junto")
    func documentGoneClearsTheSearch() {
        let (tools, _, _) = attachedTools()
        tools.search(for: "a")
        tools.searchDidUpdate(hits: hits(2), isFinished: true, isCapped: false)
        tools.setDocument(pageCount: 0)
        #expect(tools.query.isEmpty)
        #expect(tools.results.isEmpty)
        #expect(tools.searchPhase == .idle)
    }
}
