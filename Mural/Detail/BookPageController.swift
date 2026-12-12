import CoreGraphics
import Foundation
import MuralBook
import MuralKit
import Observation
import WebKit

/// O livro aberto na página do cartão: abre o EPUB fora do ator principal, mostra um capítulo por vez na `WebPage` (esquema
/// próprio, sem rede e sem o script do livro), pagina por colunas CSS e avisa cada página nova para a posição ser gravada.
///
/// Tudo o que mede ou move a página passa por uma fila (`enqueue`): virar a página, trocar de capítulo e refazer as colunas
/// depois de mudar a janela ou o tamanho do texto nunca se cruzam.
@MainActor
@Observable
final class BookPageController {
    enum Phase: Equatable {
        case loading
        case reading
        /// Com DRM ou de layout fixo: a página de aviso, com a capa e "Abrir no Livros".
        case unsupported(isProtected: Bool)
        /// Arquivo ausente, zip ou EPUB inválido, sem capítulos, ou capítulo que não carregou.
        case unreadable
    }

    private(set) var phase = Phase.loading
    private(set) var page: WebPage?
    private(set) var chapterIndex = 0
    private(set) var chapterCount = 0
    private(set) var pageIndex = 0
    private(set) var pageCount = 1
    private(set) var pagesPerSpread = 1
    /// Enquanto o capítulo carrega e chega à página certa, a página fica escondida: nada de piscar no começo do capítulo.
    private(set) var isSettling = true
    private(set) var bookTitle: String?
    private(set) var author: String?
    private(set) var cover: CGImage?
    /// O sumário do livro, já ligado aos capítulos do leitor; vazio quando o livro não tem sumário legível.
    private(set) var outline: [BookOutlineEntry] = []
    /// A busca no texto do livro (abre o zip por conta própria, fora do ator principal); `nil` até o livro abrir.
    private(set) var textSearch: BookTextSearch?

    /// Cada página nova (capítulo e fração do capítulo já lida); a página do cartão grava a posição de leitura.
    @ObservationIgnored var onPositionChange: ((Int, Double) -> Void)?

    @ObservationIgnored private var server: BookSchemeHandler?
    @ObservationIgnored private var navigationDecider: BookNavigationDecider?
    @ObservationIgnored private var chapterPaths: [String] = []
    @ObservationIgnored private var style: BookReaderStyle?
    /// O mesmo objeto que a configuração da página usa: trocar o script de estilo aqui vale para o próximo capítulo.
    @ObservationIgnored private let contentController = WKUserContentController()
    @ObservationIgnored private var observer: Task<Void, Never>?
    @ObservationIgnored private var queue: Task<Void, Never>?
    @ObservationIgnored private var relayoutTask: Task<Void, Never>?
    @ObservationIgnored private var pendingTurns = 0
    /// A página do cartão foi fechada (`stop`): nada mais abre, vira ou mede.
    @ObservationIgnored private var isStopped = false
    /// A fração da última virada de página de verdade: o que as refeitas das colunas usam para achar a página.
    @ObservationIgnored private var anchor = BookReadingAnchor()
    /// O capítulo que a página mostra de fato (`nil` enquanto carrega): ir a um achado do capítulo aberto só leva à página dele.
    @ObservationIgnored private var loadedChapter: Int?

    /// Mundo de script do app, separado do da página: o livro (mesmo que tivesse script) não alcança estas funções.
    private static let world = WKContentWorld.world(name: "mural-book-reader")
    /// Teto da capa lida para a página de aviso.
    nonisolated private static let maxCoverBytes = 8 * 1024 * 1024

    var canGoBack: Bool { phase == .reading && (pageIndex > 0 || chapterIndex > 0) }
    var canGoForward: Bool { phase == .reading && (pageIndex + pagesPerSpread < pageCount || chapterIndex + 1 < chapterCount) }

    // MARK: Abertura

    /// Abre o livro e mostra o capítulo guardado (`start`) já na página dele. Só vale na primeira chamada; volta quando a
    /// primeira página está no lugar (ou quando o livro não pôde ser aberto).
    func open(fileURL: URL?, itemID: UUID, start: (chapter: Int, fraction: Double)?, style: BookReaderStyle) async {
        guard page == nil, phase == .loading else { return }
        self.style = style
        pagesPerSpread = max(1, style.pagesPerSpread)
        let opened: OpenedBook?
        if let fileURL { opened = await Self.openBook(at: fileURL, host: itemID.uuidString.lowercased()) } else { opened = nil }
        // A página pode ter sido fechada enquanto o zip abria: não monta uma `WebPage` que ninguém vai ver.
        guard !isStopped else { return }
        guard let book = opened else {
            phase = .unreadable
            return
        }
        bookTitle = book.title
        author = book.author
        cover = book.cover
        if book.isProtected || book.isFixedLayout {
            phase = .unsupported(isProtected: book.isProtected)
            return
        }
        guard !book.chapterPaths.isEmpty, let scheme = URLScheme(BookSchemeHandler.scheme) else {
            phase = .unreadable
            return
        }
        server = book.server
        chapterPaths = book.chapterPaths
        chapterCount = book.chapterPaths.count
        outline = book.outline
        textSearch = book.textSearch

        var configuration = WebPage.Configuration()
        // Nada do livro fica gravado em disco (cache, armazenamento de site).
        configuration.websiteDataStore = .nonPersistent()
        configuration.urlSchemeHandlers[scheme] = BookWebSchemeHandler(server: book.server)
        // Primeira camada do bloqueio: o script do livro não roda (o decisor de navegação repete a regra).
        configuration.defaultNavigationPreferences.allowsContentJavaScript = false
        configuration.suppressesIncrementalRendering = true
        configuration.userContentController = contentController
        installStyleScript()
        let decider = BookNavigationDecider(server: book.server, chapterPaths: book.chapterPaths)
        navigationDecider = decider
        let page = WebPage(configuration: configuration, navigationDecider: decider)
        self.page = page
        phase = .reading
        observeNavigations(of: page)

        let chapter = min(max(start?.chapter ?? 0, 0), chapterCount - 1)
        let target: Target = start.map { .fraction($0.fraction) } ?? .start
        await enqueue { [weak self] in
            guard let self else { return }
            await self.load(chapter: chapter, target: target)
        }.value
    }

    /// Para de carregar ao sair da página: nada do livro continua trabalhando depois.
    func stop() {
        isStopped = true
        observer?.cancel()
        relayoutTask?.cancel()
        queue?.cancel()
        page?.stopLoading()
    }

    isolated deinit { stop() }

    // MARK: Comandos

    /// Avança ou volta uma página dupla (ou simples), passando de capítulo nas pontas. Com a tecla presa, no máximo duas
    /// viradas esperam na fila.
    func turn(forward: Bool) {
        guard !isStopped, phase == .reading, page != nil, pendingTurns < 2 else { return }
        pendingTurns += 1
        enqueue { [weak self] in
            guard let self else { return }
            await self.performTurn(forward: forward)
            self.pendingTurns -= 1
        }
    }

    /// Leva o livro ao capítulo e, quando o capítulo tem a âncora (`id` do sumário), à página dela. Entra na fila, como as viradas.
    func go(toChapter chapter: Int, fragment: String? = nil) {
        navigate(toChapter: chapter, target: fragment.map { .element($0) } ?? .start)
    }

    /// Leva o livro ao capítulo e à página em que cai a fração do texto dele (0 a 1): é o que um achado da busca sabe dizer.
    func go(toChapter chapter: Int, fraction: Double, highlighting query: String? = nil) {
        navigate(toChapter: chapter, target: query.map { .match($0, fraction: fraction) } ?? .fraction(fraction))
    }

    /// Tira o realce do achado (a busca do painel foi limpa ou trocada).
    func clearMatchHighlight() {
        guard page != nil else { return }
        // Na fila: uma ida a um achado ainda pendente termina antes, e o realce que ela pôs sai junto (fora da fila, ele
        // reaparecia depois de a busca ser limpa).
        enqueue { [weak self] in
            guard let page = self?.page else { return }
            _ = try? await page.callJavaScript(Self.clearMatchScript, contentWorld: Self.world)
        }
    }

    private func navigate(toChapter chapter: Int, target: Target) {
        guard !isStopped, phase == .reading, page != nil, chapterPaths.indices.contains(chapter) else { return }
        enqueue { [weak self] in
            guard let self else { return }
            // O capítulo já está na página: recarregá-lo piscaria e perderia o estado; basta levar à página do alvo.
            if self.loadedChapter == chapter {
                await self.settle(at: target)
            } else {
                await self.load(chapter: chapter, target: target)
            }
        }
    }

    /// O tema, o tamanho do texto ou o número de páginas lado a lado mudou: o próximo capítulo já nasce com o estilo novo, e o
    /// de agora refaz as colunas mantendo o trecho que se lia.
    func updateStyle(_ style: BookReaderStyle) {
        guard style != self.style else { return }
        self.style = style
        pagesPerSpread = max(1, style.pagesPerSpread)
        installStyleScript()
        relayout()
    }

    /// A área do livro mudou de tamanho: refaz as colunas na fração em que a leitura parou (`anchor`) e NÃO grava posição: refazer
    /// não é ler. Recalcular a fração da página arredondada a cada refeita faria a posição recuar um pouco por vez, e o recuo
    /// seria gravado. Espera a janela parar de mudar (150 ms) para não refazer a cada passo do redimensionamento.
    func relayout() {
        guard phase == .reading, page != nil else { return }
        relayoutTask?.cancel()
        relayoutTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.enqueue { [weak self] in
                guard let self else { return }
                await self.settle(at: .anchored, reportsPosition: false)
            }
        }
    }

    // MARK: Fila

    private enum Target {
        case start
        case end
        case fraction(Double)
        /// A página em que está o elemento com este `id` (âncora do sumário); sem ele, o começo do capítulo.
        case element(String)
        /// O achado da busca do painel: a ocorrência de `query` mais perto desta fração do texto, realçada; sem ocorrência no
        /// documento (o texto do capítulo e o do documento não são idênticos), vale a fração.
        case match(String, fraction: Double)
        /// Onde a leitura parou (`anchor`), em qualquer layout.
        case anchored
        /// A página que o próprio WebKit mostra (depois de um link interno do livro).
        case current
    }

    @discardableResult
    private func enqueue(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = queue
        let task = Task { @MainActor [weak self] in
            await withTaskCancellationHandler {
                await previous?.value
            } onCancel: {
                previous?.cancel()
            }
            guard !Task.isCancelled, self?.isStopped == false else { return }
            await work()
        }
        queue = task
        return task
    }

    private func performTurn(forward: Bool) async {
        guard let metrics = await measure() else { return }
        updatePageCount(metrics)
        // A página pode ter sido rolada por um link interno (nota de rodapé): parte de onde o WebKit está.
        pageIndex = BookPagination.page(
            atScrollOffset: metrics.offset, viewportWidth: metrics.viewportWidth, pagesPerSpread: pagesPerSpread,
            pageCount: pageCount)
        let move = BookPagination.move(
            forward: forward, page: pageIndex, pageCount: pageCount, pagesPerSpread: pagesPerSpread, chapter: chapterIndex,
            chapterCount: chapterCount)
        switch move {
        case .page(let destination):
            await scroll(to: destination, viewportWidth: metrics.viewportWidth)
            reportPosition()
        case .chapter(let chapter, let atEnd):
            await load(chapter: chapter, target: atEnd ? .end : .start)
        case .none:
            break
        }
    }

    // MARK: Capítulo

    private func load(chapter: Int, target: Target) async {
        guard let page, let server, chapterPaths.indices.contains(chapter), let url = server.url(for: chapterPaths[chapter])
        else { return }
        // Capítulo acima do teto: o servidor o recusa e o WebKit mostraria uma página em branco, sem erro. Vira o aviso.
        guard server.canServeDocument(at: chapterPaths[chapter]) else {
            phase = .unreadable
            return
        }
        isSettling = true
        loadedChapter = nil
        chapterIndex = chapter
        // O decisor só libera esta navegação; uma recarga que o próprio capítulo pedir depois é cancelada.
        navigationDecider?.expectLoad(of: url)
        // Com prazo: navegação que o WebKit descarta (política que cancela) não termina nem falha, e o capítulo ficaria escondido
        // para sempre, sem aviso.
        let outcome = await withDeadline(Self.loadDeadline) { () -> LoadOutcome in
            do {
                for try await event in page.load(URLRequest(url: url)) {
                    if case .finished = event { break }
                }
                return .finished
            } catch {
                // Interrompido por outra navegação (um clique em link interno no meio do carregamento): segue lendo.
                if let navigationError = error as? WebPage.NavigationError,
                    case .failedProvisionalNavigation(let underlying) = navigationError,
                    LinkPageController.isCancellation(underlying)
                {
                    return .interrupted
                }
                return .failed
            }
        }
        guard !Task.isCancelled, !isStopped else { return }
        switch outcome {
        case .finished:
            break
        case .interrupted:
            isSettling = false
            return
        case .failed, nil:
            if outcome == nil { page.stopLoading() }
            phase = .unreadable
            return
        }
        loadedChapter = chapter
        await settle(at: target)
        isSettling = false
    }

    private enum LoadOutcome: Sendable {
        case finished
        case interrupted
        case failed
    }

    /// Aplica o estilo (o script do começo do documento já o pôs; isto garante o de agora), mede e leva à página do alvo.
    private func settle(at target: Target, reportsPosition: Bool = true) async {
        await applyStyle()
        guard let metrics = await measure() else { return }
        updatePageCount(metrics)
        let destination: Int
        switch target {
        case .start:
            destination = 0
        case .end:
            destination = BookPagination.spreadStart(of: pageCount - 1, pagesPerSpread: pagesPerSpread)
        case .fraction(let fraction):
            destination = BookPagination.page(forFraction: fraction, pageCount: pageCount, pagesPerSpread: pagesPerSpread)
        case .match(let query, let fraction):
            let offset = await matchOffset(query, fraction: fraction)
            destination =
                offset.map {
                    BookPagination.page(
                        containingOffset: $0, viewportWidth: metrics.viewportWidth, pagesPerSpread: pagesPerSpread,
                        pageCount: pageCount)
                } ?? BookPagination.page(forFraction: fraction, pageCount: pageCount, pagesPerSpread: pagesPerSpread)
        case .element(let id):
            let offset = await elementOffset(id)
            destination =
                offset.map {
                    BookPagination.page(
                        containingOffset: $0, viewportWidth: metrics.viewportWidth, pagesPerSpread: pagesPerSpread,
                        pageCount: pageCount)
                } ?? 0
        case .anchored:
            destination = anchor.page(pageCount: pageCount, pagesPerSpread: pagesPerSpread)
        case .current:
            destination = BookPagination.page(
                atScrollOffset: metrics.offset, viewportWidth: metrics.viewportWidth, pagesPerSpread: pagesPerSpread,
                pageCount: pageCount)
        }
        await scroll(to: destination, viewportWidth: metrics.viewportWidth)
        if reportsPosition { reportPosition() }
    }

    private func updatePageCount(_ metrics: Metrics) {
        let count = BookPagination.pageCount(
            scrollWidth: metrics.scrollWidth, viewportWidth: metrics.viewportWidth, pagesPerSpread: pagesPerSpread)
        if count != pageCount { pageCount = count }
    }

    private func reportPosition() {
        anchor.record(page: pageIndex, pageCount: pageCount)
        onPositionChange?(chapterIndex, anchor.fraction)
    }

    // MARK: Navegações da própria página

    /// Um link interno do livro (sumário, nota) abriu outro arquivo: o capítulo e a página passam a ser os dele.
    private func observeNavigations(of page: WebPage) {
        // Criada antes do primeiro carregamento, para não perder nada.
        let initial = page.navigations
        observer = Task { [weak self, weak page] in
            var events = initial
            var failures = 0
            while !Task.isCancelled {
                do {
                    for try await event in events {
                        failures = 0
                        if case .finished = event { self?.navigationFinished() }
                    }
                    return
                } catch {
                    // O processo que desenha a página caiu: sem ele a página ficaria em branco, calada. Mesmo aviso de ilegível.
                    if let navigationError = error as? WebPage.NavigationError, case .webContentProcessTerminated = navigationError {
                        self?.phase = .unreadable
                        return
                    }
                    // Uma falha encerra a sequência; o carregamento que falhou já tratou o erro. Assina de novo, com teto.
                    failures += 1
                    guard !Task.isCancelled, failures < 3, let page else { return }
                    events = page.navigations
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                }
            }
        }
    }

    private func navigationFinished() {
        // O carregamento de capítulo do próprio leitor cuida de si. Documento que não é capítulo não é medido nem gravado (o
        // decisor já cancela o clique para ele; isto cobre qualquer outro caminho): mediria outro arquivo e gravaria a posição errada.
        guard !isSettling, let url = page?.url, let path = server?.entryPath(of: url),
            let chapter = chapterPaths.firstIndex(of: path)
        else { return }
        enqueue { [weak self] in
            guard let self else { return }
            self.chapterIndex = chapter
            self.loadedChapter = chapter
            await self.settle(at: .current)
        }
    }

    // MARK: Script do app

    private struct Metrics: Sendable {
        let scrollWidth: Double
        let viewportWidth: Double
        let offset: Double
    }

    private static let styleScript = """
        let style = document.getElementById('mural-book-reader-style');
        if (!style) {
          style = document.createElementNS('http://www.w3.org/1999/xhtml', 'style');
          style.id = 'mural-book-reader-style';
          document.documentElement.appendChild(style);
        }
        style.textContent = css;
        """

    private static let measureScript = """
        if (document.fonts) { await document.fonts.ready; }
        const root = document.scrollingElement || document.documentElement;
        return { w: root.scrollWidth, v: root.clientWidth, x: root.scrollLeft };
        """

    /// Onde começa o elemento do `id` (ou `name`), em pontos a partir do começo do capítulo; `null` se o capítulo não o tem. É do
    /// app (mundo próprio): o script do livro continua desligado. O `id` entra como argumento, nunca colado no texto do script.
    private static let elementScript = """
        const target = document.getElementById(id) || document.getElementsByName(id)[0];
        if (!target) { return null; }
        const root = document.scrollingElement || document.documentElement;
        return target.getBoundingClientRect().left + root.scrollLeft;
        """

    private static let scrollScript = """
        const root = document.scrollingElement || document.documentElement;
        root.scrollLeft = x;
        """

    /// O estilo entra no começo de cada documento, antes do primeiro desenho; o livro carregado depois não o vê mudar.
    private func installStyleScript() {
        guard let style else { return }
        let literal = (try? JSONEncoder().encode(style.css)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
        let source = "(function (css) {\n\(Self.styleScript)\n})(\(literal));"
        contentController.removeAllUserScripts()
        contentController.addUserScript(
            WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: Self.world))
    }

    private func applyStyle() async {
        guard let page, let style else { return }
        _ = await withDeadline {
            _ = try? await page.callJavaScript(Self.styleScript, arguments: ["css": style.css], contentWorld: Self.world)
        }
    }

    private func measure() async -> Metrics? {
        guard let page else { return nil }
        let metrics = await withDeadline { () -> Metrics? in
            guard
                let values = try? await page.callJavaScript(Self.measureScript, contentWorld: Self.world) as? [String: Any],
                let width = (values["w"] as? NSNumber)?.doubleValue, let viewport = (values["v"] as? NSNumber)?.doubleValue,
                viewport > 0
            else { return nil }
            return Metrics(scrollWidth: width, viewportWidth: viewport, offset: (values["x"] as? NSNumber)?.doubleValue ?? 0)
        }
        return metrics ?? nil
    }

    private func elementOffset(_ id: String) async -> Double? {
        guard let page else { return nil }
        let offset = await withDeadline { () -> Double? in
            let value = try? await page.callJavaScript(Self.elementScript, arguments: ["id": id], contentWorld: Self.world)
            return (value as? NSNumber)?.doubleValue
        }
        return offset ?? nil
    }

    /// Realça a ocorrência de `query` mais perto de `fraction` do texto e devolve a posição dela (script do APP, no mundo isolado:
    /// o livro não ganha nenhum script). Compara sem maiúsculas nem acentos, letra a letra, para os índices do texto e do DOM
    /// coincidirem; espaços em sequência no livro não casam com o espaço único da busca (então vale a fração).
    private func matchOffset(_ query: String, fraction: Double) async -> Double? {
        guard let page else { return nil }
        let offset = await withDeadline { () -> Double? in
            let value = try? await page.callJavaScript(
                Self.matchScript, arguments: ["q": query, "f": fraction], contentWorld: Self.world)
            return (value as? NSNumber)?.doubleValue
        }
        return offset ?? nil
    }

    private static let matchScript = """
        // Os intervalos do DOM usam UTF-16 do texto original, inclusive os acentos separados.
        const fold = (s, offsets) => {
          let result = '', pos = 0;
          for (const c of s) {
            const part = c.normalize('NFD').replace(/\\p{M}/gu, '').toLowerCase().replace(/\\s/g, ' ');
            if (offsets) for (let i = 0; i < part.length; i++) offsets.push(pos);
            result += part;
            pos += c.length;
          }
          if (offsets) offsets.push(pos);
          return result;
        };
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        const nodes = []; let text = '';
        for (let n = walker.nextNode(); n; n = walker.nextNode()) {
          if (n.parentElement && /^(SCRIPT|STYLE)$/i.test(n.parentElement.tagName)) continue;
          nodes.push({ node: n, start: text.length }); text += n.nodeValue;
        }
        const offsets = [], haystack = fold(text, offsets), needle = fold(q);
        if (!needle || !window.CSS || !CSS.highlights) return null;
        CSS.highlights.delete('mural-find');
        const target = f * haystack.length; let best = -1;
        for (let i = haystack.indexOf(needle); i >= 0; i = haystack.indexOf(needle, i + 1)) {
          if (best < 0 || Math.abs(i - target) < Math.abs(best - target)) best = i;
        }
        if (best < 0) return null;
        const place = pos => { let k = nodes.length - 1; while (k > 0 && nodes[k].start > pos) k--; return [nodes[k].node, pos - nodes[k].start]; };
        const range = document.createRange();
        const [a, ao] = place(offsets[best]), [b, bo] = place(offsets[best + needle.length] - 1);
        range.setStart(a, ao); range.setEnd(b, bo + 1);
        CSS.highlights.set('mural-find', new Highlight(range));
        const root = document.scrollingElement || document.documentElement;
        return (range.getClientRects()[0] || range.getBoundingClientRect()).left + root.scrollLeft;
        """

    private static let clearMatchScript = "if (window.CSS && CSS.highlights) CSS.highlights.delete('mural-find');"

    private func scroll(to destination: Int, viewportWidth: Double) async {
        let offset = BookPagination.scrollOffset(page: destination, viewportWidth: viewportWidth, pagesPerSpread: pagesPerSpread)
        if let page {
            _ = await withDeadline {
                _ = try? await page.callJavaScript(Self.scrollScript, arguments: ["x": offset], contentWorld: Self.world)
            }
        }
        pageIndex = destination
    }

    // MARK: Prazo

    /// Prazo de cada chamada de script na página. `callJavaScript` não tem tempo-limite: `document.fonts.ready` que não resolve,
    /// ou um processo de conteúdo que travou, deixaria a página escondida (`isSettling`) e a fila de comandos paradas para sempre.
    private static let scriptDeadline = Duration.seconds(10)
    /// Prazo para um capítulo terminar de carregar do zip (já aberto na memória): bem acima do necessário, só para não esconder
    /// a falha para sempre.
    private static let loadDeadline = Duration.seconds(30)

    private func withDeadline<T: Sendable>(
        _ limit: Duration = BookPageController.scriptDeadline, _ work: @escaping @MainActor () async -> T
    ) async -> T? {
        await runWithDeadline(limit, work)
    }

    // MARK: Leitura do arquivo

    nonisolated private struct OpenedBook: Sendable {
        let server: BookSchemeHandler
        let chapterPaths: [String]
        let title: String?
        let author: String?
        let cover: CGImage?
        let isProtected: Bool
        let isFixedLayout: Bool
        let outline: [BookOutlineEntry]
        let textSearch: BookTextSearch?
    }

    /// Abre o zip e o OPF fora do ator principal. Os capítulos são os da ordem de leitura linear que o leitor mostra (XHTML ou
    /// SVG); a capa só é lida para a página de aviso.
    @concurrent
    private nonisolated static func openBook(at url: URL, host: String) async -> OpenedBook? {
        guard let archive = try? ZipArchive(url: url), let package = try? EpubPackage(archive: archive) else { return nil }
        let unsupported = package.isProtected || package.isFixedLayout
        var cover: CGImage?
        if unsupported, let item = package.coverImage, let entry = archive.entry(named: item.path), entry.size <= maxCoverBytes,
            let data = try? archive.data(for: entry)
        {
            // O mesmo decodificador das demais capas: confere o tamanho declarado antes de decodificar.
            cover = await BookCoverLoader.decode(data)
        }
        let readable: Set<String> = ["application/xhtml+xml", "image/svg+xml"]
        let chapters = package.spine().filter { item in
            let type = item.mediaType.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return readable.contains(type.lowercased())
        }
        let paths = chapters.map(\.path)
        // Livro recusado (DRM, layout fixo) não abre no leitor: sem sumário nem busca.
        var outline: [BookOutlineEntry] = []
        var textSearch: BookTextSearch?
        if !unsupported {
            outline = BookOutlineEntry.entries(from: EpubOutline(package: package, archive: archive), chapterPaths: paths)
            textSearch = BookTextSearch(
                archive: archive, chapterPaths: paths, titles: BookOutlineEntry.titles(of: outline, chapterCount: paths.count))
        }
        return OpenedBook(
            server: BookSchemeHandler(host: host, archive: archive, package: package), chapterPaths: paths,
            title: package.title, author: package.authors.first, cover: cover, isProtected: package.isProtected,
            isFixedLayout: package.isFixedLayout, outline: outline, textSearch: textSearch)
    }
}

/// Roda `work` e devolve o resultado, ou `nil` se passar do prazo. A chamada que estourou não é interrompida (o WebKit não
/// permite): ela termina sozinha, sem que ninguém espere por ela. Serve a toda chamada de `callJavaScript`, que não tem prazo.
@MainActor
func runWithDeadline<T: Sendable>(
    _ limit: Duration, _ work: @escaping @MainActor () async -> T
) async -> T? {
    let race = DeadlineRace<T>()
    return await withTaskCancellationHandler {
        guard !Task.isCancelled else { return nil }
        return await withCheckedContinuation { continuation in
            race.continuation = continuation
            race.worker = Task {
                guard !Task.isCancelled else { return }
                race.finish(await work())
            }
            race.timer = Task {
                do { try await Task.sleep(for: limit) } catch { return }
                race.finish(nil)
            }
        }
    } onCancel: {
        Task { @MainActor in race.finish(nil) }
    }
}

/// Entrega o primeiro resultado e cancela a espera restante, mesmo se o WebKit não responder.
@MainActor
private final class DeadlineRace<T: Sendable> {
    var continuation: CheckedContinuation<T?, Never>?
    var timer: Task<Void, Never>?
    var worker: Task<Void, Never>?

    func finish(_ value: T?) {
        guard let continuation else { return }
        self.continuation = nil
        timer?.cancel()
        worker?.cancel()
        timer = nil
        worker = nil
        continuation.resume(returning: value)
    }
}
