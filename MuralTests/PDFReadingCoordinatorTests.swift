import PDFKit
import Testing

@testable import Mural

/// A ligação entre as ferramentas de leitura e o `PDFView`: o que o painel pede chega ao documento e volta.
@MainActor
@Suite("Painel de leitura e PDFView")
struct PDFReadingCoordinatorTests {
    private struct Rig {
        let view: PDFView
        let coordinator: PDFKitView.Coordinator
        let tools: ReadingTools
    }

    /// Um `PDFView` com o documento já dentro e as ferramentas ligadas a ele pelo coordenador, como o `makeNSView` faz.
    private func rig(_ document: PDFDocument) -> Rig {
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 900, height: 600))
        view.document = document
        let coordinator = PDFKitView.Coordinator(
            itemID: UUID(), url: URL(fileURLWithPath: "/tmp/leitura.pdf"), session: nil, onLoadStateChange: { _ in })
        let tools = ReadingTools()
        coordinator.attachReading(tools, to: view)
        tools.setDocument(pageCount: document.pageCount)
        return Rig(view: view, coordinator: coordinator, tools: tools)
    }

    @Test("Clicar numa linha do painel leva o PDFView até a página")
    func goToPageMovesTheView() throws {
        let document = try PDFReadingFixtures.document(pages: ["Um", "Dois", "Três"])
        let rig = rig(document)
        rig.tools.goToPage(2)
        let page = try #require(rig.view.currentPage)
        #expect(document.index(for: page) == 2)
        rig.coordinator.invalidate()
    }

    @Test("A busca realça os achados, seleciona o atual, anda com próximo e tudo some ao fechar o painel")
    func searchHighlightsSelectsAndClears() async throws {
        let document = try PDFReadingFixtures.document(pages: [
            "Introdução. A ação do usuário é simples.", "AÇÃO em maiúsculas e acao sem acento.", "Terceira página sem nada.",
        ])
        let rig = rig(document)
        rig.tools.beginSearch()
        rig.tools.search(for: "acao")
        #expect(await PDFReadingFixtures.wait { rig.tools.searchPhase == .finished })
        #expect(rig.tools.results.count == 3)
        #expect(rig.tools.searchSummary == "1 de 3")
        #expect(rig.view.highlightedSelections?.count == 3)
        #expect(rig.view.currentSelection != nil)

        rig.tools.nextResult()
        #expect(rig.tools.searchSummary == "2 de 3")
        let page = try #require(rig.view.currentPage)
        #expect(document.index(for: page) == rig.tools.results[1].pageIndex)

        rig.tools.close()
        #expect((rig.view.highlightedSelections ?? []).isEmpty)
        #expect(rig.view.currentSelection == nil)
        #expect(!document.isFinding)
        rig.coordinator.invalidate()
    }

    @Test("Trocar o texto no meio da busca cancela a anterior e só vale a nova")
    func typingCancelsThePreviousSearch() async throws {
        let body = (0..<40).map { "linha \($0) com palavra e Palavra e PALAVRA." }.joined(separator: "\n")
        let document = try PDFReadingFixtures.document(pages: Array(repeating: body, count: 10))
        let rig = rig(document)
        rig.tools.search(for: "palavra")
        rig.tools.search(for: "linha 39")
        #expect(await PDFReadingFixtures.wait { rig.tools.searchPhase == .finished })
        #expect(rig.tools.results.count == 10, "só os achados de 'linha 39' ficam")
        rig.coordinator.invalidate()
    }

    @Test("Ao fechar a página o coordenador solta os comandos e esvazia o painel")
    func invalidateDetachesTheTools() async throws {
        let document = try PDFReadingFixtures.document(pages: ["Um texto", "Outro texto"])
        let rig = rig(document)
        rig.tools.search(for: "texto")
        #expect(await PDFReadingFixtures.wait { rig.tools.searchPhase == .finished })
        rig.coordinator.invalidate()
        #expect(rig.tools.pageCount == 0)
        #expect(rig.tools.results.isEmpty)
        #expect(rig.tools.searchPhase == .idle)
        rig.tools.goToPage(0)
        #expect(!document.isFinding)
    }
}
