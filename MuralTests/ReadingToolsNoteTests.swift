import Foundation
import MuralEditorKit
import MuralKit
import StretchText
import StretchTextUI
import Testing

@testable import Mural

/// Dono de mentira da página da nota (o `NotePageContent`).
private final class NoteOwner {}

/// O painel de leitura da página de uma NOTA: sumário pelos títulos, busca no texto (também nos parágrafos dobrados), pedidos de
/// rolagem e a troca para outro tipo de página.
@MainActor
@Suite("Ferramentas de leitura da nota")
struct ReadingToolsNoteTests {
    static let source = """
        # Visita à obra

        A visita é na segunda. Medir a parede norte antes do meio-dia.

        ## Materiais

        Levar as amostras de tecido. O leque de cores fica no carro.

        ## Prazos

        Entrega na sexta. Cobrar o marceneiro sobre a parede do fundo.
        """

    static func result(_ text: String = source) -> FoldResult {
        NoteFolding.fold(text, record: nil)
    }

    private func attachedTools(_ text: String = source) -> (tools: ReadingTools, owner: NoteOwner, itemID: UUID) {
        let tools = ReadingTools()
        let owner = NoteOwner()
        let itemID = UUID()
        tools.attachNote(itemID: itemID, result: Self.result(text), owner: owner)
        return (tools, owner, itemID)
    }

    // MARK: Painel

    @Test("Com uma nota na página o painel tem sumário e busca, sem destaques nem duas páginas")
    func panelForANote() {
        let (tools, _, _) = attachedTools()
        #expect(tools.isNote)
        #expect(!tools.isBook)
        #expect(tools.hasDocument)
        #expect(tools.availableTabs == [.outline, .search])
        #expect(!tools.canToggleTwoPages)
        #expect(tools.note.headings.map(\.title) == ["Visita à obra", "Materiais", "Prazos"])
    }

    @Test("A nota que sai da página fecha o painel e esvazia tudo; a saída de uma nota antiga não apaga a nova")
    func detachNote() {
        let (tools, owner, _) = attachedTools()
        tools.open()
        tools.search(for: "parede")
        #expect(tools.hasResults)

        tools.detachNote(owner: NoteOwner())
        #expect(tools.isNote, "outro dono: nada muda")
        #expect(tools.hasResults)

        tools.detachNote(owner: owner)
        #expect(!tools.isNote)
        #expect(!tools.isPanelOpen)
        #expect(!tools.hasResults)
        #expect(tools.note.index == nil)
        #expect(tools.query.isEmpty)
    }

    @Test("Um PDF que abre depois tira a nota do painel")
    func pdfReplacesTheNote() {
        let (tools, _, _) = attachedTools()
        let pdfOwner = NoteOwner()
        tools.attachPDF(PDFReadingCommands(goToPage: { _ in }), owner: pdfOwner)
        #expect(!tools.isNote)
        #expect(tools.note.index == nil)
        #expect(tools.availableTabs == ReadingPanelTab.allCases)
    }

    // MARK: Sumário

    @Test("Clicar num título pede a rolagem até o bloco dele e já o marca como o título atual")
    func goToHeading() throws {
        let (tools, _, _) = attachedTools()
        let materials = try #require(tools.note.headings.first { $0.title == "Materiais" })
        tools.goToNoteHeading(materials.id)
        #expect(tools.note.currentHeadingID == materials.id)
        let request = try #require(tools.note.scrollRequest)
        #expect(request.block == materials.block)
        #expect(request.reason == .heading)

        let first = request.serial
        tools.goToNoteHeading(materials.id)
        #expect(try #require(tools.note.scrollRequest).serial > first, "pedir o mesmo título de novo rola de novo")
        tools.goToNoteHeading(99)
        #expect(tools.note.currentHeadingID == materials.id, "título que não existe é ignorado")
    }

    @Test("Os blocos à vista dizem o título em que se lê")
    func visibleBlocksSetTheCurrentHeading() throws {
        let (tools, _, _) = attachedTools()
        let headings = tools.note.headings
        tools.note.visibleBlocksChanged([headings[2].block + 1, headings[2].block + 2])
        #expect(tools.note.currentHeadingID == headings[2].id)
        tools.note.visibleBlocksChanged([headings[1].block + 1, headings[2].block])
        #expect(tools.note.currentHeadingID == headings[1].id)
        tools.note.visibleBlocksChanged([])
        #expect(tools.note.currentHeadingID == headings[1].id, "sem blocos à vista a marca fica")
    }

    @Test("O título clicado segura a marca enquanto está à vista e a pessoa não rolou")
    func clickedHeadingHoldsTheMark() throws {
        let (tools, _, _) = attachedTools()
        let headings = tools.note.headings
        // Depois da rolagem, o último bloco da seção anterior ainda aparece acima do título.
        let visible = [headings[2].block - 1, headings[2].block, headings[2].block + 1]

        tools.goToNoteHeading(headings[2].id)
        tools.note.visibleBlocksChanged(visible)
        #expect(tools.note.currentHeadingID == headings[2].id, "o bloco de cima não troca a marca")

        tools.note.userDidScroll()
        tools.note.visibleBlocksChanged(visible)
        #expect(tools.note.currentHeadingID == headings[1].id, "depois que a pessoa rola, vale o primeiro bloco à vista")

        tools.goToNoteHeading(headings[2].id)
        tools.note.visibleBlocksChanged([headings[0].block + 1])
        #expect(tools.note.currentHeadingID == headings[0].id, "o título saiu da janela: a marca volta à regra")
    }

    // MARK: Busca

    @Test("Buscar acha no texto escondido do parágrafo dobrado, seleciona o primeiro achado e pede a rolagem até ele")
    func searchSelectsTheFirstHit() throws {
        let (tools, _, _) = attachedTools()
        tools.beginSearch()
        #expect(tools.isPanelOpen)
        #expect(tools.tab == .search)
        tools.search(for: "marceneiro")

        #expect(tools.results.count == 1)
        #expect(tools.currentResult == 0)
        #expect(tools.searchSummary == "1 de 1")
        #expect(tools.place(of: tools.results[0]) == "Prazos")
        #expect(tools.note.current == 0)
        #expect(!tools.note.stretchesToOpen.isEmpty, "o parágrafo dobrado precisa abrir para o realce cair no lugar")
        let request = try #require(tools.note.scrollRequest)
        #expect(request.reason == .match)
        #expect(request.block == tools.results[0].pageIndex)
    }

    @Test("⌘G e ⇧⌘G andam pelos achados dando a volta, e o achado atual muda de realce")
    func stepsThroughHits() {
        let (tools, _, _) = attachedTools()
        tools.search(for: "parede")
        #expect(tools.results.count == 2)
        #expect(tools.currentResult == 0)
        tools.nextResult()
        #expect(tools.currentResult == 1)
        #expect(tools.note.current == 1)
        tools.nextResult()
        #expect(tools.currentResult == 0, "dá a volta")
        tools.previousResult()
        #expect(tools.currentResult == 1)

        let highlights = tools.note.highlights(isOpen: { _ in true })
        #expect(highlights.count == 2)
        #expect(highlights.map(\.isCurrent) == [false, true])
    }

    @Test("Um achado dentro de parágrafo que a pessoa fechou de novo não é pintado")
    func closedStretchHighlightsAreSkipped() {
        let (tools, _, _) = attachedTools()
        tools.search(for: "marceneiro")
        #expect(tools.note.highlights(isOpen: { _ in true }).count == 1)
        #expect(tools.note.highlights(isOpen: { _ in false }).isEmpty)
    }

    @Test("Esvaziar o campo tira os achados, os realces e a lista de trechos para abrir")
    func clearingTheSearch() {
        let (tools, _, _) = attachedTools()
        tools.search(for: "parede")
        tools.clearSearch()
        #expect(tools.results.isEmpty)
        #expect(tools.note.matches.isEmpty)
        #expect(tools.note.stretchesToOpen.isEmpty)
        #expect(tools.note.current == nil)
        #expect(tools.searchSummary.isEmpty)
    }

    @Test("Sem achado a contagem diz isso, e a consulta só com espaços não busca")
    func noHits() {
        let (tools, _, _) = attachedTools()
        tools.search(for: "zzzz")
        #expect(tools.searchSummary == "Nenhum resultado")
        tools.search(for: "   ")
        #expect(tools.searchSummary.isEmpty)
    }

    @Test("Texto novo da mesma nota refaz a lista e mantém o achado selecionado; outra nota zera a busca")
    func textChangeRefreshesTheSearch() throws {
        let (tools, owner, itemID) = attachedTools()
        tools.search(for: "parede")
        tools.nextResult()
        #expect(tools.currentResult == 1)

        // A mesma nota com um parágrafo a mais (uma tarefa marcada ou uma frase nova).
        tools.attachNote(itemID: itemID, result: Self.result(Self.source + "\n\nMais uma parede aqui."), owner: owner)
        #expect(tools.results.count == 3)
        #expect(tools.currentResult == 1)
        #expect(tools.note.current == 1)

        // Outra nota: a busca da anterior não vale.
        tools.attachNote(itemID: UUID(), result: Self.result(), owner: owner)
        #expect(tools.results.isEmpty)
        #expect(tools.query.isEmpty)
        #expect(tools.searchSummary.isEmpty)
    }

    @Test("A busca no fim de uma nota longa aponta para a parte visível do código e o sumário mantém o destino")
    func largeNoteTargets() async throws {
        let body = String(repeating: "print(123)\n", count: 20_000)
        let text = "# Registro\n\n```swift\n" + body + "fimUnico\n```\n\n## Conclusão"
        let item = BoardItem(kind: .text, title: "Registro", text: text)
        let prepared = try await PreparedNote.load(item, folds: true)
        let rows = try #require(prepared.rows)
        let tools = ReadingTools()
        let owner = NoteOwner()
        tools.attachNote(itemID: item.id, result: try #require(prepared.result), rows: rows, owner: owner)
        tools.search(for: "fimUnico")
        let request = try #require(tools.note.scrollRequest)
        let row = try #require(request.row)
        #expect(row == rows.anchor(block: request.block, offset: body.count))
        #expect(row != rows.anchor(block: request.block, offset: 0))
        let heading = try #require(tools.note.headings.last)
        tools.goToNoteHeading(heading.id)
        #expect(tools.note.scrollRequest?.row?.block == heading.block)
        tools.attachNote(itemID: item.id, result: Self.result(), owner: owner)
        tools.goToNoteHeading(0)
        #expect(tools.note.scrollRequest?.row == nil)
    }

    // MARK: Busca de conteúdo

    @Test("O pedido da busca de conteúdo espera a nota entrar na página e então busca o termo")
    func startNoteSearchWaitsForTheNote() async throws {
        let tools = ReadingTools()
        let owner = NoteOwner()
        let launch = Task { await tools.startNoteSearch(for: "marceneiro") }
        try await Task.sleep(for: .milliseconds(120))
        #expect(!tools.isPanelOpen, "sem nota na página nada acontece")
        tools.attachNote(itemID: UUID(), result: Self.result(), owner: owner)
        await launch.value

        #expect(tools.isPanelOpen)
        #expect(tools.tab == .search)
        #expect(tools.query == "marceneiro")
        #expect(tools.results.count == 1)
        #expect(tools.currentResult == 0)
        #expect(tools.note.scrollRequest?.reason == .match)
    }

    @Test("Passado o prazo sem nota na página o pedido desiste")
    func startNoteSearchGivesUp() async {
        let tools = ReadingTools()
        await tools.startNoteSearch(for: "marceneiro", timeout: .milliseconds(150))
        #expect(!tools.isPanelOpen)
        #expect(tools.query.isEmpty)
    }
}
