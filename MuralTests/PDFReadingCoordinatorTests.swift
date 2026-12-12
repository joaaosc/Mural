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
    private func makeRig(_ document: PDFDocument) -> Rig {
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 900, height: 600))
        view.document = document
        let coordinator = PDFKitView.Coordinator(
            itemID: UUID(), url: URL(fileURLWithPath: "/tmp/leitura.pdf"), session: nil, onLoadStateChange: { _ in })
        let tools = ReadingTools()
        coordinator.attachReading(tools, to: view)
        tools.setDocument(pageCount: document.pageCount)
        // Sem sessão não há posição a restaurar: a instalação libera o botão de duas páginas.
        coordinator.install(on: view)
        return Rig(view: view, coordinator: coordinator, tools: tools)
    }

    private func currentIndex(of view: PDFView, in document: PDFDocument) -> Int? {
        view.currentPage.map { document.index(for: $0) }
    }

    @Test("Limites de zoom invertidos ou inválidos não formam intervalos impossíveis")
    func safeScaleRange() {
        #expect(PDFKitView.Coordinator.scaleRange(minimum: 3, maximum: 2) == 3...3)
        #expect(PDFKitView.Coordinator.scaleRange(minimum: Double.nan, maximum: .infinity) == 0...0)
        #expect(PDFKitView.Coordinator.scaleRange(minimum: 1, maximum: 5) == 1...5)
    }

    @Test("Clicar numa linha do painel leva o PDFView até a página")
    func goToPageMovesTheView() async throws {
        let document = try PDFReadingFixtures.document(pages: ["Um", "Dois", "Três"])
        let rig = makeRig(document)
        rig.tools.goToPage(2)
        #expect(await PDFReadingFixtures.wait { currentIndex(of: rig.view, in: document) == 2 })
        rig.coordinator.invalidate()
    }

    @Test("A busca realça os achados, seleciona o atual, anda com próximo e tudo some ao fechar o painel")
    func searchHighlightsSelectsAndClears() async throws {
        let document = try PDFReadingFixtures.document(pages: [
            "Introdução. A ação do usuário é simples.", "AÇÃO em maiúsculas e acao sem acento.", "Terceira página sem nada.",
        ])
        let rig = makeRig(document)
        rig.tools.beginSearch()
        rig.tools.search(for: "acao")
        #expect(await PDFReadingFixtures.wait { rig.tools.searchPhase == .finished })
        #expect(rig.tools.results.count == 3)
        #expect(rig.tools.searchSummary == "1 de 3")
        #expect(rig.view.highlightedSelections?.count == 3)
        #expect(rig.view.currentSelection != nil)

        rig.tools.nextResult()
        #expect(rig.tools.searchSummary == "2 de 3")
        #expect(
            await PDFReadingFixtures.wait {
                currentIndex(of: rig.view, in: document) == rig.tools.results[1].pageIndex
            })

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
        let rig = makeRig(document)
        rig.tools.search(for: "palavra")
        rig.tools.search(for: "linha 39")
        #expect(await PDFReadingFixtures.wait { rig.tools.searchPhase == .finished })
        #expect(rig.tools.results.count == 10, "só os achados de 'linha 39' ficam")
        rig.coordinator.invalidate()
    }

    @Test("Ao fechar a página o coordenador solta os comandos e esvazia o painel")
    func invalidateDetachesTheTools() async throws {
        let document = try PDFReadingFixtures.document(pages: ["Um texto", "Outro texto"])
        let rig = makeRig(document)
        rig.tools.search(for: "texto")
        #expect(await PDFReadingFixtures.wait { rig.tools.searchPhase == .finished })
        rig.coordinator.invalidate()
        #expect(rig.tools.pageCount == 0)
        #expect(rig.tools.results.isEmpty)
        #expect(rig.tools.searchPhase == .idle)
        rig.tools.goToPage(0)
        #expect(!document.isFinding)
    }

    // MARK: Duas páginas

    @Test("Duas páginas: o PDFView muda de modo, liga o ajuste automático e continua na mesma página")
    func twoPagesKeepsThePage() async throws {
        // Doze páginas e a sexta como alvo: com a rolagem folgada acima e abaixo, o PDFView consegue pôr o destino no alto do
        // quadro nos dois modos (num documento curto o fim da rolagem esconderia a diferença).
        let document = try PDFReadingFixtures.document(pages: (1...12).map { "Página \($0)" })
        let rig = makeRig(document)
        rig.view.go(to: try #require(document.page(at: 5)))
        #expect(await PDFReadingFixtures.wait { currentIndex(of: rig.view, in: document) == 5 })
        rig.view.autoScales = false

        rig.coordinator.setTwoPages(true, in: rig.view)
        #expect(rig.view.displayMode == .twoUpContinuous)
        #expect(rig.view.displaysAsBook)
        #expect(rig.view.autoScales, "a escala de uma página não serve para duas")
        try await Task.sleep(for: .milliseconds(250))
        #expect(currentIndex(of: rig.view, in: document) == 5)

        rig.coordinator.setTwoPages(false, in: rig.view)
        #expect(rig.view.displayMode == .singlePageContinuous)
        #expect(!rig.view.displaysAsBook)
        try await Task.sleep(for: .milliseconds(250))
        #expect(currentIndex(of: rig.view, in: document) == 5)
        rig.coordinator.invalidate()
    }

    @Test("Pedir o modo que já está em uso não refaz nada")
    func sameModeIsIgnored() throws {
        let document = try PDFReadingFixtures.document(pages: ["Um", "Dois"])
        let rig = makeRig(document)
        rig.view.autoScales = false
        rig.coordinator.setTwoPages(false, in: rig.view)
        #expect(!rig.view.autoScales, "o zoom manual fica quando o modo não muda")
        rig.coordinator.invalidate()
    }

    @Test("Trocar só o estado ajustado, com o mesmo fator de escala, também avisa o controlador de zoom")
    func fittedStateChangeNotifiesZoom() throws {
        let suiteName = "PDFReadingCoordinatorTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }
        let document = try PDFReadingFixtures.document(pages: ["Um", "Dois"])
        let rig = makeRig(document)
        let zoom = DetailZoomController(defaults: defaults)
        zoom.target = .pdf
        rig.coordinator.zoom = zoom
        zoom.attachPDF(PDFZoomCommands(view: rig.view), owner: rig.coordinator)
        rig.coordinator.restoreDidChange(in: rig.view)
        #expect(zoom.pdfIsFitted)

        // Zoom manual no mesmo fator: o PDFView não troca a escala, mas o quadro do PDF precisa reler o estado.
        let before = zoom.pdfRevision
        rig.view.autoScales = false
        rig.coordinator.restoreDidChange(in: rig.view)
        #expect(zoom.pdfRevision > before)
        #expect(!zoom.pdfIsFitted)

        // Duas páginas religam o ajuste: o controlador é avisado mesmo que o fator fique igual.
        let afterManual = zoom.pdfRevision
        rig.coordinator.setTwoPages(true, in: rig.view)
        #expect(zoom.pdfRevision > afterManual)
        #expect(zoom.pdfIsFitted)
        rig.coordinator.invalidate()
    }

    @Test("O botão de duas páginas espera a restauração da posição terminar")
    func twoPagesButtonWaitsForRestoration() throws {
        let document = try PDFReadingFixtures.document(pages: ["Um", "Dois"])
        let view = PDFView(frame: CGRect(x: 0, y: 0, width: 900, height: 600))
        view.document = document
        let coordinator = PDFKitView.Coordinator(
            itemID: UUID(), url: URL(fileURLWithPath: "/tmp/leitura.pdf"), session: nil, onLoadStateChange: { _ in })
        let tools = ReadingTools()
        coordinator.attachReading(tools, to: view)
        tools.setDocument(pageCount: document.pageCount)
        #expect(!tools.canToggleTwoPages, "a posição ainda não foi restaurada")
        coordinator.install(on: view)
        #expect(tools.canToggleTwoPages)
        coordinator.invalidate()
    }
}
