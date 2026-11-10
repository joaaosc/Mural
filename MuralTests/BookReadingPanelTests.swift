import Foundation
import MuralBook
import Testing

@testable import Mural

/// Dono de mentira dos comandos do livro (o `BookReadingBridge`).
private final class BookOwner {}

/// O que o painel pediu ao leitor de livros.
@MainActor
private final class BookRecorder {
    var chapters: [(Int, String?)] = []
    var searches: [String] = []
    var cancelCount = 0
    var shown: [Int] = []

    var commands: BookReadingCommands {
        BookReadingCommands(
            goToChapter: { [self] chapter, fragment in chapters.append((chapter, fragment)) },
            search: { [self] in searches.append($0) },
            cancelSearch: { [self] in cancelCount += 1 },
            showResult: { [self] in shown.append($0) })
    }
}

/// Sumário e busca do livro no painel de leitura: a conta dos níveis, a busca no texto e a ligação com as ferramentas de leitura.
@MainActor
@Suite("Painel de leitura do livro")
struct BookReadingPanelTests {
    // MARK: Sumário

    /// Sumário de teste: "A" (0) com filhos "A1" (1) e "A2" (1, com o neto "A2a" no nível 2), depois "B" (0) e o solto "C" (0).
    private let entries: [BookOutlineEntry] = [
        .init(id: 0, title: "A", level: 0, chapterIndex: 0, fragment: nil, hasChildren: true),
        .init(id: 1, title: "A1", level: 1, chapterIndex: 0, fragment: "a1", hasChildren: false),
        .init(id: 2, title: "A2", level: 1, chapterIndex: 1, fragment: nil, hasChildren: true),
        .init(id: 3, title: "A2a", level: 2, chapterIndex: 1, fragment: "a2a", hasChildren: false),
        .init(id: 4, title: "B", level: 0, chapterIndex: 3, fragment: nil, hasChildren: false),
        .init(id: 5, title: "C", level: 0, chapterIndex: nil, fragment: nil, hasChildren: false),
    ]

    @Test("As entradas do sumário do EPUB ligam-se aos capítulos do leitor, com título, âncora e filhos")
    func entriesFollowTheEpubOutline() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BookOutline-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try ZipArchive(url: BookTestEpub.make(in: root))
        let package = try EpubPackage(archive: archive)
        let paths = package.spine().map(\.path)
        #expect(paths == [BookTestEpub.chapter1Path, BookTestEpub.chapter2Path])

        let result = BookOutlineEntry.entries(from: EpubOutline(package: package, archive: archive), chapterPaths: paths)
        #expect(result.map(\.title) == ["Primeiro capítulo", "Meio do primeiro", "Segundo capítulo"])
        #expect(result.map(\.level) == [0, 1, 0])
        #expect(result.map(\.chapterIndex) == [0, 0, 1])
        #expect(result.map(\.fragment) == [nil, "meio", "secao"])
        #expect(result.map(\.hasChildren) == [true, false, false])
        // Sem nenhum capítulo conhecido pelo leitor, as linhas ficam apagadas (sem destino), mas continuam na lista.
        let unlinked = BookOutlineEntry.entries(from: EpubOutline(package: package, archive: archive), chapterPaths: [])
        #expect(unlinked.count == 3 && unlinked.allSatisfy { $0.chapterIndex == nil })
        #expect(BookOutlineEntry.titles(of: result, chapterCount: 3) == ["Primeiro capítulo", "Segundo capítulo", ""])
    }

    @Test("Recolher uma linha esconde todos os descendentes dela e só eles")
    func collapsingHidesDescendants() {
        func ids(_ collapsed: Set<Int>) -> [Int] { BookOutlineEntry.visible(entries, collapsed: collapsed).map(\.id) }
        #expect(ids([]) == [0, 1, 2, 3, 4, 5])
        #expect(ids([0]) == [0, 4, 5], "A recolhida esconde A1, A2 e A2a")
        #expect(ids([2]) == [0, 1, 2, 4, 5], "A2 recolhida esconde só A2a")
        #expect(ids([0, 2]) == [0, 4, 5])
        #expect(ids([1, 4, 5]) == [0, 1, 2, 3, 4, 5], "linha sem filhos não esconde nada, mesmo marcada")
    }

    @Test("A linha atual é a do capítulo mais adiantado já começado, a primeira dele")
    func currentLineFollowsTheChapter() {
        #expect(BookOutlineEntry.currentID(in: entries, chapter: 0) == 0, "A e A1 são do capítulo 0: vale a primeira")
        #expect(BookOutlineEntry.currentID(in: entries, chapter: 1) == 2, "A2 abre o capítulo 1")
        #expect(BookOutlineEntry.currentID(in: entries, chapter: 2) == 2, "o capítulo 2 não tem linha: fica sob a da parte em que está")
        #expect(BookOutlineEntry.currentID(in: entries, chapter: 3) == 4)
        #expect(BookOutlineEntry.currentID(in: entries, chapter: 9) == 4, "depois do último, a última linha com destino")
        #expect(BookOutlineEntry.currentID(in: [], chapter: 0) == nil)
        let late = [BookOutlineEntry(id: 0, title: "X", level: 0, chapterIndex: 4, fragment: nil, hasChildren: false)]
        #expect(BookOutlineEntry.currentID(in: late, chapter: 1) == nil, "ainda antes da primeira linha")
    }

    @Test("Os ancestrais de uma linha vão do pai direto até a raiz")
    func ancestors() {
        #expect(BookOutlineEntry.ancestorIDs(of: 3, in: entries) == [2, 0])
        #expect(BookOutlineEntry.ancestorIDs(of: 1, in: entries) == [0])
        #expect(BookOutlineEntry.ancestorIDs(of: 4, in: entries) == [])
        #expect(BookOutlineEntry.ancestorIDs(of: 99, in: entries) == [])
    }

    // MARK: Busca

    @Test("A busca ignora maiúsculas e acentos, numera os achados e guarda a fração e o trecho de cada um")
    func matchesFoldCaseAndAccents() {
        let text = "Era uma vez um Farol. Depois, outro FAROL e o fárol de novo." as NSString
        let result = BookTextSearch.matches(in: text, query: "farol", chapter: 2, title: "Faróis", firstID: 10, limit: 500)
        #expect(!result.hasMore)
        #expect(result.hits.map(\.id) == [10, 11, 12])
        #expect(result.hits.allSatisfy { $0.chapterIndex == 2 && $0.chapterTitle == "Faróis" })
        let fractions = result.hits.map(\.fraction)
        #expect(fractions == fractions.sorted() && fractions[0] > 0 && fractions[2] < 1)
        #expect(abs(fractions[0] - Double(text.range(of: "Farol").location) / Double(text.length)) < 1e-9)
        #expect(result.hits[0].snippet.contains("Farol"))
        #expect(result.hits[0].label == "Capítulo 3 · Faróis")
        #expect(
            result.hits[0].panelHit == PDFSearchHit(id: 10, pageIndex: 2, pageLabel: "Capítulo 3 · Faróis", snippet: result.hits[0].snippet)
        )
    }

    @Test("O teto de achados corta a lista e avisa que havia mais; sem título o rótulo é só o número")
    func limitAndLabel() {
        let text = String(repeating: "ab ", count: 10) as NSString
        let capped = BookTextSearch.matches(in: text, query: "ab", chapter: 0, title: "", firstID: 0, limit: 4)
        #expect(capped.hits.count == 4 && capped.hasMore)
        #expect(capped.hits[0].label == "Capítulo 1")
        let exact = BookTextSearch.matches(in: text, query: "ab", chapter: 0, title: "", firstID: 0, limit: 10)
        #expect(exact.hits.count == 10 && !exact.hasMore, "exatamente o teto não é 'havia mais'")
        let none = BookTextSearch.matches(in: text, query: "zz", chapter: 0, title: "", firstID: 0, limit: 10)
        #expect(none.hits.isEmpty && !none.hasMore)
        #expect(BookTextSearch.matches(in: text, query: "", chapter: 0, title: "", firstID: 0, limit: 10).hits.isEmpty)
        #expect(BookTextSearch.matches(in: "" as NSString, query: "ab", chapter: 0, title: "", firstID: 0, limit: 10).hits.isEmpty)
    }

    @Test("A busca percorre os capítulos do livro, avisa o andamento e termina uma vez, no fim")
    func searchWalksTheBook() async throws {
        let engine = try makeEngine()
        let log = ProgressLog()
        await engine.search(for: "farol") { log.append($0) }
        let last = try #require(log.steps.last)
        #expect(last.isFinished && !last.isCapped)
        #expect(last.hits.count == 4)
        #expect(last.hits.map(\.chapterIndex) == [0, 0, 1, 1])
        #expect(last.hits.map(\.id) == [0, 1, 2, 3])
        #expect(last.hits.map(\.chapterTitle) == ["Primeiro capítulo", "Primeiro capítulo", "Segundo capítulo", "Segundo capítulo"])
        #expect(log.steps.dropLast().allSatisfy { !$0.isFinished }, "só o último aviso diz que acabou")
        #expect(log.steps.count >= 2, "cada capítulo com achados avisa")
        // A segunda busca usa o texto guardado e dá o mesmo resultado, também sem acento e em maiúsculas.
        let again = ProgressLog()
        await engine.search(for: "FAROL") { again.append($0) }
        #expect(again.steps.last?.hits == last.hits)
        let accents = ProgressLog()
        await engine.search(for: "paragrafo 7 de capitulo um", limit: 500) { accents.append($0) }
        #expect(accents.steps.last?.hits.count == 1, "acentos não atrapalham: 'Parágrafo 7 de capítulo um'")
    }

    @Test("Com o teto de achados a busca para no meio do livro e diz que há mais")
    func searchStopsAtTheCap() async throws {
        let engine = try makeEngine()
        let log = ProgressLog()
        await engine.search(for: "parágrafo", limit: 5) { log.append($0) }
        let last = try #require(log.steps.last)
        #expect(last.isFinished && last.isCapped && last.hits.count == 5)
        #expect(last.hits.allSatisfy { $0.chapterIndex == 0 }, "parou no primeiro capítulo, sem ler o resto")
    }

    @Test("Busca já cancelada não avisa ninguém")
    func cancelledSearchIsSilent() async throws {
        let engine = try makeEngine()
        let log = ProgressLog()
        let task = Task { await engine.search(for: "farol") { log.append($0) } }
        task.cancel()
        await task.value
        #expect(log.steps.isEmpty)
    }

    // MARK: Ferramentas de leitura

    @Test("O livro abre o painel com sumário e busca, sem destaques nem as duas páginas do PDF")
    func bookTools() {
        let tools = ReadingTools()
        let recorder = BookRecorder()
        let owner = BookOwner()
        #expect(!tools.isBook && tools.availableTabs == ReadingPanelTab.allCases)

        tools.attachBook(recorder.commands, owner: owner)
        tools.setBook(outline: entries, chapterCount: 4)
        tools.setRestoring(false)
        #expect(tools.isBook && tools.hasDocument)
        #expect(tools.availableTabs == [.outline, .search])
        #expect(!tools.canToggleTwoPages)
        #expect(tools.bookOutline == entries)

        tools.setBookChapter(2)
        #expect(tools.bookChapter == 2)
        tools.goToChapter(1, fragment: "a2a")
        tools.goToChapter(7, fragment: nil)
        #expect(
            recorder.chapters.count == 1 && recorder.chapters[0].0 == 1 && recorder.chapters[0].1 == "a2a", "capítulo fora da faixa não sai"
        )

        tools.detachBook(owner: owner)
        #expect(!tools.isBook && !tools.hasDocument && tools.bookOutline.isEmpty && tools.bookChapter == 0)
    }

    @Test("A busca no livro mostra a contagem sem escolher achado, e escolher leva o leitor ao achado")
    func bookSearch() {
        let tools = ReadingTools()
        let recorder = BookRecorder()
        let owner = BookOwner()
        tools.attachBook(recorder.commands, owner: owner)
        tools.setBook(outline: entries, chapterCount: 4)

        tools.search(for: "  farol ")
        #expect(recorder.searches == ["farol"])
        #expect(tools.searchSummary == "Buscando…")
        let hits = (0..<3).map { PDFSearchHit(id: $0, pageIndex: $0, pageLabel: "Capítulo \($0 + 1)", snippet: "trecho \($0)") }
        tools.searchDidUpdate(hits: hits, isFinished: true, isCapped: false)
        #expect(tools.currentResult == nil, "no livro nada é escolhido sozinho: escolher troca de capítulo")
        #expect(recorder.shown.isEmpty)
        #expect(tools.searchSummary == "3 resultados")
        tools.searchDidUpdate(hits: Array(hits.prefix(1)), isFinished: true, isCapped: false)
        #expect(tools.searchSummary == "1 resultado")

        tools.searchDidUpdate(hits: hits, isFinished: true, isCapped: true)
        #expect(tools.searchSummary == "3+ resultados")
        // ⌘G a partir do nada vai ao primeiro; escolher uma linha vai à linha.
        tools.nextResult()
        #expect(tools.currentResult == 0 && recorder.shown == [0])
        #expect(tools.searchSummary == "1 de 3+")
        tools.selectResult(2)
        #expect(tools.currentResult == 2 && recorder.shown == [0, 2])

        tools.clearSearch()
        #expect(recorder.cancelCount == 1)
        #expect(tools.searchPhase == .idle && tools.results.isEmpty)
    }

    @Test("A saída de um livro antigo não apaga o livro novo, e o PDF que chega limpa o que era do livro")
    func ownersAndSwitching() {
        let tools = ReadingTools()
        let first = BookOwner()
        let second = BookOwner()
        let recorder = BookRecorder()
        tools.attachBook(recorder.commands, owner: first)
        tools.setBook(outline: entries, chapterCount: 4)
        // O livro novo chega antes de o antigo sair.
        tools.attachBook(recorder.commands, owner: second)
        tools.setBook(outline: entries, chapterCount: 4)
        tools.detachBook(owner: first)
        #expect(tools.isBook && tools.bookChapterCount == 4, "o dono antigo não derruba o novo")

        let pdfOwner = BookOwner()
        tools.attachPDF(PDFReadingCommands(goToPage: { _ in }), owner: pdfOwner)
        tools.setDocument(pageCount: 3)
        #expect(!tools.isBook && tools.bookOutline.isEmpty && tools.bookChapterCount == 0)
        #expect(tools.availableTabs == ReadingPanelTab.allCases)
        tools.detachBook(owner: second)
        #expect(tools.pageCount == 3, "a saída tardia do livro não mexe no PDF")
    }

    // MARK: Apoio

    private func makeEngine() throws -> BookTextSearch {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BookSearch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        // O zip fica todo na memória do `ZipArchive(data:)`: a pasta temporária pode sumir logo.
        let archive = try ZipArchive(data: Data(contentsOf: BookTestEpub.make(in: root)))
        let package = try EpubPackage(archive: archive)
        let paths = package.spine().map(\.path)
        let outline = BookOutlineEntry.entries(from: EpubOutline(package: package, archive: archive), chapterPaths: paths)
        return BookTextSearch(
            archive: archive, chapterPaths: paths, titles: BookOutlineEntry.titles(of: outline, chapterCount: paths.count))
    }
}

/// Guarda os avisos de andamento de uma busca (entregues no ator principal).
@MainActor
private final class ProgressLog {
    private(set) var steps: [BookTextSearch.Progress] = []
    func append(_ progress: BookTextSearch.Progress) { steps.append(progress) }
}
