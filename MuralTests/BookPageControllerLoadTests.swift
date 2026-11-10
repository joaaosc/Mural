import AppKit
import SwiftUI
import Testing
import WebKit

@testable import Mural

/// O leitor de livros de ponta a ponta, com uma `WebPage` de verdade e um EPUB montado no teste: a regra de navegação
/// (`BookNavigationDecider`) só deixa passar o capítulo que o leitor pediu, e isto prova que, com ela, o livro CARREGA, vira
/// as páginas, passa ao capítulo seguinte e volta; depois, que o sumário e a busca do painel levam o leitor ao lugar certo.
///
/// A página fica numa janela do app, atrás das outras (como em `LinkPagePreviewTests`): o WebKit só tem largura de área visível
/// dentro de uma janela, e sem largura o leitor não mede nem pagina. Nenhuma espera é sem prazo: um livro que não carrega
/// reprova o teste em vez de travar a rodada.
@Suite("Leitor de livros: carga, viradas, sumário e busca", .serialized)
@MainActor
struct BookPageControllerLoadTests {
    private static let viewport = LiveBookConfig.viewport
    private static let deadline = LiveBookConfig.deadline

    // MARK: Carga e viradas

    @Test("O livro carrega, vira as páginas, passa ao capítulo 2 e volta ao fim do capítulo 1")
    func bookLoadsAndTurnsAcrossChapters() async throws {
        let book = try await LiveBook.open()
        defer { book.close() }
        let controller = book.controller
        let page = book.page

        // Capítulo 1: fase de leitura, título do documento certo e várias páginas medidas.
        #expect(controller.phase == .reading)
        #expect(controller.chapterCount == 2)
        #expect(controller.chapterIndex == 0)
        #expect(page.title == "Capítulo um", "título do documento: \(String(describing: page.title))")
        #expect(page.url?.lastPathComponent == "cap1.xhtml", "\(String(describing: page.url))")
        let chapter1Pages = controller.pageCount
        #expect(chapter1Pages > 1, "o capítulo 1 devia ter várias páginas: \(chapter1Pages)")
        #expect(controller.pageIndex == 0)
        #expect(!controller.canGoBack)
        #expect(controller.canGoForward)

        // Vira as páginas até passar ao capítulo 2 (nunca mais que o dobro das páginas: a conta não pode girar em falso).
        var turns = 0
        while controller.chapterIndex == 0, turns < chapter1Pages * 2 {
            let before = (controller.chapterIndex, controller.pageIndex)
            controller.turn(forward: true)
            await waitUntil("a virada \(turns + 1) terminar", timeout: Self.deadline) {
                !controller.isSettling && (controller.chapterIndex, controller.pageIndex) != before
            }
            turns += 1
        }
        #expect(controller.chapterIndex == 1, "depois de \(turns) viradas ainda no capítulo \(controller.chapterIndex + 1)")
        #expect(turns > 1, "as viradas andam página a página antes de passar de capítulo: \(turns)")
        await waitUntil("o capítulo 2 aparecer e ser paginado", timeout: Self.deadline) {
            !controller.isSettling && controller.pageCount > 1 && page.title == "Capítulo dois"
        }
        #expect(page.url?.lastPathComponent == "cap2.xhtml", "\(String(describing: page.url))")
        #expect(controller.pageIndex == 0)
        #expect(controller.canGoBack)

        // Volta: do começo do capítulo 2 ao fim do capítulo 1.
        controller.turn(forward: false)
        await waitUntil("voltar ao capítulo 1", timeout: Self.deadline) {
            !controller.isSettling && controller.chapterIndex == 0 && page.title == "Capítulo um" && controller.pageCount > 1
        }
        #expect(page.url?.lastPathComponent == "cap1.xhtml", "\(String(describing: page.url))")
        #expect(controller.pageIndex == controller.pageCount - 1, "voltar de um capítulo cai na última página do anterior")
        #expect(controller.phase == .reading)
    }

    // MARK: Sumário

    @Test("O sumário do livro chega ligado aos capítulos do leitor")
    func outlineIsLinkedToChapters() async throws {
        let book = try await LiveBook.open()
        defer { book.close() }

        #expect(
            book.controller.outline == [
                BookOutlineEntry(
                    id: 0, title: "Primeiro capítulo", level: 0, chapterIndex: 0, fragment: nil, hasChildren: true),
                BookOutlineEntry(
                    id: 1, title: "Meio do primeiro", level: 1, chapterIndex: 0, fragment: "meio", hasChildren: false),
                BookOutlineEntry(
                    id: 2, title: "Segundo capítulo", level: 0, chapterIndex: 1, fragment: "secao", hasChildren: false),
            ])
    }

    @Test("Ir a uma âncora do sumário deixa o elemento na página à vista, no mesmo capítulo e em outro")
    func goingToAnAnchorShowsTheElement() async throws {
        let book = try await LiveBook.open()
        defer { book.close() }
        let controller = book.controller

        // Mesmo capítulo: sem recarregar. A âncora "meio" fica no meio do capítulo, bem depois da primeira página.
        let before = controller.pageIndex
        controller.go(toChapter: 0, fragment: "meio")
        await waitUntil("a página da âncora aparecer", timeout: Self.deadline) { controller.pageIndex != before }
        let meioLeft = await book.left(of: "meio")
        let visible = try #require(meioLeft, "o capítulo 1 devia ter o elemento #meio")
        #expect(visible >= 0 && visible < Self.viewport.width, "#meio devia estar na página à vista: x = \(visible)")
        #expect(controller.chapterIndex == 0)

        // Outro capítulo: carrega o capítulo 2 e leva à âncora do título dele.
        controller.go(toChapter: 1, fragment: "secao")
        await waitUntil("o capítulo 2 aparecer", timeout: Self.deadline) {
            controller.chapterIndex == 1 && !controller.isSettling && book.page.title == "Capítulo dois"
        }
        let headingLeft = await book.left(of: "secao")
        let heading = try #require(headingLeft)
        #expect(heading >= 0 && heading < Self.viewport.width, "#secao devia estar na página à vista: x = \(heading)")

        // Âncora que o capítulo não tem: só o capítulo, no começo.
        controller.go(toChapter: 0, fragment: "nao-existe")
        await waitUntil("o capítulo 1 voltar", timeout: Self.deadline) {
            controller.chapterIndex == 0 && !controller.isSettling && book.page.title == "Capítulo um"
        }
        #expect(controller.pageIndex == 0)
    }

    // MARK: Painel de leitura

    @Test("Pelo painel: o sumário leva ao capítulo e a busca acha, conta e leva ao trecho no capítulo certo")
    func panelDrivesTheReader() async throws {
        let tools = ReadingTools()
        let book = try await LiveBook.open(tools: tools)
        defer { book.close() }
        let controller = book.controller

        // O painel recebe o livro: sumário, capítulo atual e só as abas do livro.
        #expect(tools.isBook && tools.hasDocument)
        #expect(tools.bookOutline.count == 3 && tools.bookChapterCount == 2 && tools.bookChapter == 0)
        #expect(tools.availableTabs == [.outline, .search])
        #expect(!tools.canToggleTwoPages, "as duas páginas do menu são do PDF")

        // Sumário: a linha do capítulo 2 leva o livro a ele, e a ponte avisa o painel.
        tools.goToChapter(1, fragment: "secao")
        await waitUntil("o capítulo 2 aparecer", timeout: Self.deadline) {
            controller.chapterIndex == 1 && !controller.isSettling && book.page.title == "Capítulo dois"
        }
        book.bridge?.chapterDidChange()
        #expect(tools.bookChapter == 1)
        #expect(BookOutlineEntry.currentID(in: tools.bookOutline, chapter: tools.bookChapter) == 2)

        // Busca: "farol" aparece duas vezes em cada capítulo; nada é escolhido sozinho (escolher troca de capítulo).
        tools.search(for: "farol")
        await waitUntil("a busca terminar", timeout: Self.deadline) { tools.searchPhase == .finished }
        #expect(tools.results.count == 4)
        #expect(tools.results.map(\.pageIndex) == [0, 0, 1, 1], "capítulo de cada achado")
        #expect(tools.results.first?.pageLabel == "Capítulo 1 · Primeiro capítulo")
        #expect(tools.currentResult == nil)
        #expect(tools.searchSummary == "4 resultados")
        #expect(controller.chapterIndex == 1, "digitar não muda a leitura de lugar")

        // Escolher o primeiro achado (no parágrafo do meio do capítulo 1) leva ao capítulo 1 e à página perto dele.
        tools.selectResult(0)
        await waitUntil("o capítulo 1 voltar", timeout: Self.deadline) {
            controller.chapterIndex == 0 && !controller.isSettling && book.page.title == "Capítulo um"
        }
        #expect(tools.currentResult == 0)
        #expect(tools.searchSummary == "1 de 4")
        let meioX = await book.left(of: "meio")
        let scrolled = await book.scrollLeft()
        let absolute = try #require(meioX) + (try #require(scrolled))
        let truePage = Int(absolute / Self.viewport.width)
        // A posição é a fração do TEXTO do capítulo: o parágrafo do meio cai a menos de uma página da página dele.
        #expect(
            abs(controller.pageIndex - truePage) <= 1,
            "o achado está na página \(truePage + 1) e o leitor foi à página \(controller.pageIndex + 1) de \(controller.pageCount)")

        // O achado fica realçado no texto (por um script do app, o livro não ganha nenhum) e o realce está na página à vista.
        let marked = await book.highlightedText()
        #expect(marked?.lowercased() == "farol", "trecho realçado: \(String(describing: marked))")
        let markedX = try #require(await book.highlightLeft(), "o realce devia ter posição")
        #expect(markedX >= 0 && markedX < Self.viewport.width, "o realce devia estar na página à vista: x = \(markedX)")

        // ⌘G anda para o seguinte (o segundo achado ainda é do capítulo 1: sem recarregar), e ⇧⌘G volta.
        tools.nextResult()
        #expect(tools.currentResult == 1)
        tools.previousResult()
        #expect(tools.currentResult == 0)

        // Limpar a busca tira o realce.
        tools.clearSearch()
        await waitUntil("o realce sumir", timeout: Self.deadline) { await book.highlightedText() == nil }
    }
}

/// Medidas e prazos comuns dos testes do leitor.
@MainActor
private enum LiveBookConfig {
    static let viewport = CGSize(width: 800, height: 600)
    static let deadline = Duration.seconds(20)
    static let style = BookReaderStyle(
        look: ReadingPaper.theme.look(themePaper: PaletteRGB(1, 1, 1), appearance: .light), fontDesign: .serif, lineSpacing: .normal,
        textScale: 1, pagesPerSpread: 1)
    /// Mundo de script só do teste (o do leitor é privado dele); enxerga o mesmo DOM.
    static let world = WKContentWorld.world(name: "mural-book-test")
}

/// Um livro aberto no leitor, com a página numa janela atrás das outras.
@MainActor
private final class LiveBook {
    let controller: BookPageController
    let root: URL
    let page: WebPage
    let bridge: BookReadingBridge?
    private let window: NSWindow
    private let opening: Task<Void, Never>

    private init(
        root: URL, page: WebPage, window: NSWindow, opening: Task<Void, Never>, controller: BookPageController,
        bridge: BookReadingBridge?
    ) {
        self.controller = controller
        self.root = root
        self.page = page
        self.window = window
        self.opening = opening
        self.bridge = bridge
    }

    /// Abre o livro de teste e espera o capítulo 1 aparecer paginado; com `tools`, liga o painel de leitura como a tela faz.
    static func open(tools: ReadingTools? = nil) async throws -> LiveBook {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BookLoad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let epub = try BookTestEpub.make(in: root)
        let controller = BookPageController()
        let opening = Task { await controller.open(fileURL: epub, itemID: UUID(), start: nil, style: LiveBookConfig.style) }
        // A janela entra assim que a `WebPage` existe, antes de o capítulo terminar de carregar (como a tela do app faz).
        while controller.page == nil, controller.phase == .loading { await Task.yield() }
        guard let page = controller.page else {
            opening.cancel()
            try? FileManager.default.removeItem(at: root)
            throw LiveBookError.didNotOpen("a fase ficou \(controller.phase)")
        }
        let size = LiveBookConfig.viewport
        let hosting = NSHostingView(rootView: WebView(page).frame(width: size.width, height: size.height))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.orderBack(nil)

        await waitUntil("o capítulo 1 aparecer e ser paginado", timeout: LiveBookConfig.deadline) {
            controller.phase == .reading && !controller.isSettling && controller.pageCount > 1
        }
        var bridge: BookReadingBridge?
        if let tools, controller.phase == .reading {
            bridge = BookReadingBridge(controller: controller, tools: tools)
            bridge?.attach()
        }
        guard controller.phase == .reading, controller.pageCount > 1 else {
            controller.stop()
            window.close()
            opening.cancel()
            try? FileManager.default.removeItem(at: root)
            throw LiveBookError.didNotOpen("fase \(controller.phase), \(controller.pageCount) páginas")
        }
        return LiveBook(root: root, page: page, window: window, opening: opening, controller: controller, bridge: bridge)
    }

    func close() {
        bridge?.detach()
        controller.stop()
        window.close()
        opening.cancel()
        try? FileManager.default.removeItem(at: root)
    }

    /// Onde o elemento começa na área visível (x em pontos); `nil` se o capítulo não o tem.
    func left(of id: String) async -> Double? {
        let value = try? await page.callJavaScript(
            "const e = document.getElementById(id); return e ? e.getBoundingClientRect().left : null",
            arguments: ["id": id], contentWorld: LiveBookConfig.world)
        return (value as? NSNumber)?.doubleValue
    }

    /// O texto do trecho realçado pelo achado da busca (CSS Custom Highlight `mural-find`); `nil` sem realce.
    func highlightedText() async -> String? {
        let value = try? await page.callJavaScript(
            "const h = CSS.highlights.get('mural-find'); return h ? Array.from(h).map(r => r.toString()).join('|') : null",
            contentWorld: LiveBookConfig.world)
        return value as? String
    }

    /// Onde o trecho realçado começa na área visível (x em pontos); `nil` sem realce.
    func highlightLeft() async -> Double? {
        let value = try? await page.callJavaScript(
            "const h = CSS.highlights.get('mural-find'); const r = h && Array.from(h)[0]; return r ? r.getBoundingClientRect().left : null",
            contentWorld: LiveBookConfig.world)
        return (value as? NSNumber)?.doubleValue
    }

    func scrollLeft() async -> Double? {
        let value = try? await page.callJavaScript(
            "return (document.scrollingElement || document.documentElement).scrollLeft", contentWorld: LiveBookConfig.world)
        return (value as? NSNumber)?.doubleValue
    }
}

private enum LiveBookError: Error, CustomStringConvertible {
    case didNotOpen(String)
    var description: String {
        switch self {
        case .didNotOpen(let reason): "o livro não abriu: \(reason)"
        }
    }
}
