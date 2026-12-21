import Foundation
import MuralEditorKit
import Observation
import StretchText

/// Comandos que o `PDFKitView` entrega às ferramentas de leitura ao montar. O `PDFView` é do AppKit e fica com o `PDFKitView`,
/// como acontece com os do zoom (`PDFZoomCommands`).
struct PDFReadingCommands {
    /// Leva o PDF à página, contada a partir de 0.
    var goToPage: (Int) -> Void
    /// Começa a busca pelo texto (já sem espaços nas pontas), cancelando a anterior. Os achados voltam por `searchDidUpdate`.
    var search: (String) -> Void = { _ in }
    /// Cancela a busca e tira o realce do documento.
    var cancelSearch: () -> Void = {}
    /// Seleciona o achado no documento e leva a rolagem até ele.
    var showResult: (Int) -> Void = { _ in }
}

/// Comandos que o leitor de livros entrega às ferramentas de leitura ao abrir o livro (o painel é o mesmo do PDF).
struct BookReadingCommands {
    /// Leva o livro ao capítulo (posição na ordem de leitura) e, havendo, à âncora dele.
    var goToChapter: (Int, String?) -> Void
    /// Começa a busca pelo texto (já sem espaços nas pontas), cancelando a anterior. Os achados voltam por `searchDidUpdate`.
    var search: (String) -> Void
    /// Cancela a busca em andamento.
    var cancelSearch: () -> Void
    /// Leva o livro ao achado da lista (a posição na lista de achados).
    var showResult: (Int) -> Void
}

/// Em que ponto está a busca no documento.
enum ReadingSearchPhase: Equatable, Sendable {
    case idle
    case searching
    case finished
}

/// As ferramentas de leitura da página de PDF ou de livro aberta: o painel da direita (aberto ou não), o que ele mostra e o que o
/// documento entregou. Uma instância por janela, esvaziada a cada troca de página (`reset()`), como o `DetailZoomController`.
///
/// No livro, a busca usa a mesma lista e o mesmo contador do PDF: o "lugar" do achado (`PDFSearchHit.pageIndex`, `pageLabel`) é o
/// capítulo. O livro não tem destaques, e o sumário vem de `bookOutline`.
@MainActor
@Observable
final class ReadingTools {
    /// A preferência global de duas páginas (`@AppStorage`), a mesma para todos os PDFs.
    /// shortcut: uma preferência só para todos os documentos; por documento fica para depois, junto das notas.
    static let twoPagesKey = "pdfTwoPages"

    /// O painel está à mostra.
    private(set) var isPanelOpen = false

    /// Total de páginas do PDF aberto; 0 enquanto ele carrega ou quando não abriu.
    private(set) var pageCount = 0

    /// O sumário do PDF aberto, achatado; vazio quando o documento não tem sumário.
    private(set) var outline: [PDFOutlineEntry] = []

    /// A página aberta é um livro (EPUB): o painel mostra o sumário e a busca dele, sem destaques.
    private(set) var isBook = false
    /// O sumário do livro aberto, achatado; vazio quando o livro não tem sumário.
    private(set) var bookOutline: [BookOutlineEntry] = []
    /// Quantos capítulos o livro aberto tem; 0 enquanto ele carrega.
    private(set) var bookChapterCount = 0
    /// O capítulo em que a leitura está (posição na ordem de leitura).
    private(set) var bookChapter = 0

    /// A página aberta é uma nota: o painel mostra o sumário dela (os títulos do Markdown) e a busca no texto. O que a nota entrega
    /// (títulos, achados, pedido de rolagem) mora em `note`.
    private(set) var isNote = false
    let note = NoteReading()

    /// A aba do painel à mostra.
    var tab: ReadingPanelTab = .outline

    /// O texto do campo de busca (`reading-search-field`). Quem muda o texto chama `search(for:)`.
    var query = ""
    private(set) var results: [PDFSearchHit] = []
    /// O achado selecionado no documento.
    private(set) var currentResult: Int?
    private(set) var searchPhase = ReadingSearchPhase.idle
    /// A busca parou no teto de achados: há mais do que a lista mostra.
    private(set) var resultsAreCapped = false
    /// Sobe a cada pedido de foco no campo de busca (⌘F); o campo atende o que ainda não atendeu.
    private(set) var searchFocusRequest = 0

    /// O PDF ainda está voltando à posição de leitura gravada. Trocar de uma para duas páginas nessa hora disputaria a posição com
    /// a restauração, então o botão fica desligado até ela terminar.
    private(set) var isRestoringPosition = true

    /// Os destaques do PDF aberto (aba "Destaques" e menu Formatar).
    let highlights = ReadingHighlights()

    @ObservationIgnored private var commands: PDFReadingCommands?
    @ObservationIgnored private var goToBookChapter: ((Int, String?) -> Void)?
    /// A página (a partir de 0) em que a busca em andamento quer o primeiro achado escolhido; `nil` escolhe o primeiro do documento.
    @ObservationIgnored private var preferredPage: Int?
    @ObservationIgnored private var owner: ObjectIdentifier?

    var hasDocument: Bool { pageCount > 0 || bookChapterCount > 0 || isNote }

    /// As abas que o painel oferece: o livro e a nota não têm destaques (ficam para o PDF).
    var availableTabs: [ReadingPanelTab] {
        isBook || isNote ? [.outline, .search] : ReadingPanelTab.allCases
    }

    var hasResults: Bool { !results.isEmpty }

    /// Dá para trocar entre uma e duas páginas: o documento abriu e a posição de leitura já foi restaurada.
    /// Só vale para o PDF: o livro decide sozinho entre uma e duas páginas, pela largura da janela.
    var canToggleTwoPages: Bool { !isBook && !isNote && hasDocument && !isRestoringPosition }

    // MARK: Painel

    func togglePanel() {
        if isPanelOpen { close() } else { open() }
    }

    func open() {
        isPanelOpen = true
    }

    /// Fecha o painel e a busca com ele: cancela a pesquisa em andamento e tira o realce do documento.
    func close() {
        isPanelOpen = false
        clearSearch()
    }

    /// Outra página abriu (ou a de PDF fechou): o painel volta fechado, na aba do sumário. O que veio do documento (`pageCount`,
    /// `outline`) não é tocado, porque pode já ser o do PDF novo; quem o zera é `detachPDF`.
    func reset() {
        close()
        tab = .outline
    }

    // MARK: Documento

    /// O `PDFKitView` entrega os comandos ao montar; `owner` evita que a saída de um PDF antigo apague os do novo.
    func attachPDF(_ commands: PDFReadingCommands, owner: AnyObject) {
        self.commands = commands
        self.owner = ObjectIdentifier(owner)
        dropNote()
        // Se a saída do livro anterior chegar depois (outro dono), o que era dele não pode sobrar no painel do PDF.
        isBook = false
        goToBookChapter = nil
        if bookChapterCount != 0 { bookChapterCount = 0 }
        if !bookOutline.isEmpty { bookOutline = [] }
    }

    func detachPDF(owner: AnyObject) {
        guard self.owner == ObjectIdentifier(owner) else { return }
        commands = nil
        self.owner = nil
        setDocument(pageCount: 0)
    }

    /// O leitor de livros entrega os comandos ao abrir o livro; `owner` evita que a saída de um livro antigo apague os do novo.
    func attachBook(_ book: BookReadingCommands, owner: AnyObject) {
        // A busca reaproveita os comandos do PDF (não há páginas a visitar).
        commands = PDFReadingCommands(
            goToPage: { _ in }, search: book.search, cancelSearch: book.cancelSearch, showResult: book.showResult)
        goToBookChapter = book.goToChapter
        self.owner = ObjectIdentifier(owner)
        dropNote()
        isBook = true
        // O mesmo cuidado, ao contrário: nada de PDF sobra no painel do livro.
        setDocument(pageCount: 0)
    }

    func detachBook(owner: AnyObject) {
        guard self.owner == ObjectIdentifier(owner) else { return }
        commands = nil
        goToBookChapter = nil
        self.owner = nil
        isBook = false
        setBook(outline: [], chapterCount: 0)
    }

    /// O livro abriu (ou saiu): o painel mostra o sumário dele ou, sem sumário, a lista de capítulos.
    func setBook(outline: [BookOutlineEntry], chapterCount: Int) {
        let count = max(0, chapterCount)
        if bookChapterCount != count { bookChapterCount = count }
        let entries = count > 0 ? outline : []
        if bookOutline != entries { bookOutline = entries }
        if count == 0 {
            bookChapter = 0
            if searchPhase != .idle || !query.isEmpty { clearSearch() }
        }
    }

    /// A leitura chegou a outro capítulo (virada de página, sumário, achado): o sumário marca a linha dele.
    func setBookChapter(_ chapter: Int) {
        if bookChapter != chapter { bookChapter = chapter }
    }

    /// Leva o livro ao capítulo e à âncora dele (clique numa linha do sumário).
    func goToChapter(_ chapter: Int, fragment: String? = nil) {
        guard (0..<bookChapterCount).contains(chapter) else { return }
        goToBookChapter?(chapter, fragment)
    }

    // MARK: Busca

    /// ⌘F: abre o painel na aba Busca e pede o teclado no campo.
    func beginSearch() {
        isPanelOpen = true
        tab = .search
        searchFocusRequest &+= 1
    }

    /// Busca o texto no documento. A cada tecla: cancela a busca anterior e esvazia a lista; texto vazio só cancela. Com
    /// `preferringPage`, o achado escolhido de início é o primeiro daquela página (se o documento não tiver nenhum nela, o do
    /// começo), em vez de saltar para o primeiro do documento.
    func search(for text: String, preferringPage page: Int? = nil) {
        if query != text { query = text }
        preferredPage = page
        results = []
        currentResult = nil
        resultsAreCapped = false
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, let commands else {
            searchPhase = .idle
            commands?.cancelSearch()
            return
        }
        searchPhase = .searching
        commands.search(term)
    }

    /// Esvazia o campo e a lista e cancela a busca.
    func clearSearch() {
        search(for: "")
    }

    /// Esc no campo de busca: com texto, limpa; com o campo vazio, fecha o painel.
    func dismissSearch() {
        if query.isEmpty { close() } else { clearSearch() }
    }

    /// Os achados que o documento já entregou (a busca é assíncrona e a lista cresce). O primeiro vira o atual. Atualização de uma
    /// busca que já foi cancelada chega depois do cancelamento e é ignorada.
    func searchDidUpdate(hits: [PDFSearchHit], isFinished: Bool, isCapped: Bool) {
        guard searchPhase != .idle else { return }
        results = hits
        resultsAreCapped = isCapped
        searchPhase = isFinished ? .finished : .searching
        // No livro, escolher um achado troca de capítulo (e grava a posição de leitura): só quando a pessoa escolhe, nunca enquanto
        // digita.
        guard currentResult == nil, !hits.isEmpty, !isBook else { return }
        if let page = preferredPage, let onPage = hits.firstIndex(where: { $0.pageIndex == page }) {
            selectResult(onPage)
        } else if preferredPage == nil || isFinished {
            // Sem página preferida, o primeiro que chegar; com ela, só se esperou até o fim e a página não tem achado.
            selectResult(0)
        }
    }

    func nextResult() {
        stepResult(by: 1)
    }

    func previousResult() {
        stepResult(by: -1)
    }

    /// Seleciona o achado no documento e na lista.
    func selectResult(_ index: Int) {
        guard results.indices.contains(index) else { return }
        currentResult = index
        commands?.showResult(index)
    }

    /// Anda entre os achados dando a volta nas pontas (⌘G e ⇧⌘G).
    private func stepResult(by delta: Int) {
        guard !results.isEmpty else { return }
        let count = results.count
        let start = currentResult ?? (delta > 0 ? -1 : 0)
        selectResult(((start + delta) % count + count) % count)
    }

    /// O texto do contador (`reading-search-count`): "3 de 12", ou o estado da busca quando ainda não há achado.
    var searchSummary: String {
        switch searchPhase {
        case .idle:
            return ""
        case .searching where results.isEmpty:
            return String(localized: "Buscando…", comment: "Contador da busca no painel de leitura, enquanto procura")
        case .finished where results.isEmpty:
            return String(localized: "Nenhum resultado", comment: "Contador da busca no painel de leitura")
        case .searching, .finished:
            let total = resultsAreCapped ? "\(results.count)+" : "\(results.count)"
            if isBook, currentResult == nil {
                return resultsAreCapped
                    ? String(
                        localized: "\(total) resultados",
                        comment: "Contador da busca no livro quando há mais do que o limite; o valor é o número com um +, como 100+")
                    : String(localized: "\(results.count) resultados", comment: "Contador da busca no livro; o valor é a quantidade")
            }
            return String(
                localized: "\((currentResult ?? 0) + 1) de \(total)",
                comment: "Contador da busca. Os valores são a posição do achado atual e o total, como 3 de 12.")
        }
    }

    /// O documento chegou (ou saiu): o painel mostra o sumário dele ou, sem sumário, as páginas.
    func setDocument(outline: [PDFOutlineEntry] = [], pageCount: Int) {
        let count = max(0, pageCount)
        if self.pageCount != count { self.pageCount = count }
        // Sem páginas não há para onde ir: o sumário de um documento que não abriu não vale.
        let entries = count > 0 ? outline : []
        if self.outline != entries { self.outline = entries }
        // Documento que saiu: os achados e o texto buscado eram dele.
        if count == 0, searchPhase != .idle || !query.isEmpty { clearSearch() }
    }

    func setRestoring(_ isRestoring: Bool) {
        if isRestoringPosition != isRestoring { isRestoringPosition = isRestoring }
    }

    func goToPage(_ index: Int) {
        guard (0..<pageCount).contains(index) else { return }
        commands?.goToPage(index)
    }

    // MARK: Nota

    /// A página de leitura de uma nota entrega o texto dobrado; o painel passa a mostrar o sumário e a busca dela. Chamado de novo
    /// com o texto novo da mesma nota (uma tarefa marcada), refaz o índice e a busca em curso. `owner` evita que a saída de uma
    /// nota antiga apague a nova.
    func attachNote(itemID: UUID, result: FoldResult, rows: MarkdownRows? = nil, owner: AnyObject) {
        let isSameNote = isNote && self.owner == ObjectIdentifier(owner) && note.itemID == itemID
        // A busca da nota anterior (ou do PDF) não vale para esta.
        if !isSameNote { clearSearch() }
        self.owner = ObjectIdentifier(owner)
        isBook = false
        goToBookChapter = nil
        if bookChapterCount != 0 { bookChapterCount = 0 }
        if !bookOutline.isEmpty { bookOutline = [] }
        // Nada de PDF sobra no painel da nota. Não é `setDocument(pageCount: 0)`: ele limparia a busca em curso.
        if pageCount != 0 { pageCount = 0 }
        if !outline.isEmpty { outline = [] }
        commands = PDFReadingCommands(
            goToPage: { _ in },
            search: { [weak self] term in self?.searchNote(term) },
            cancelSearch: { [weak self] in self?.note.clearSearch() },
            showResult: { [weak self] position in self?.note.show(position) })
        isNote = true
        note.load(itemID: itemID, result: result, rows: rows)
        if isSameNote, searchPhase != .idle { refreshNoteSearch() }
    }

    func detachNote(owner: AnyObject) {
        guard self.owner == ObjectIdentifier(owner) else { return }
        clearSearch()
        commands = nil
        self.owner = nil
        dropNote()
        // Sem nota na página (outra aberta, ou a edição começou) não há o que o painel mostrar.
        reset()
    }

    /// Clicar numa linha do sumário da nota.
    func goToNoteHeading(_ id: Int) {
        note.goToHeading(id)
    }

    private func dropNote() {
        guard isNote else { return }
        isNote = false
        note.unload()
    }

    /// A busca na nota é síncrona: o texto já está na memória, então a lista chega inteira de uma vez.
    private func searchNote(_ term: String) {
        let outcome = note.search(term)
        searchDidUpdate(hits: outcome.hits, isFinished: true, isCapped: outcome.isCapped)
    }

    /// O texto da nota mudou com a busca ligada: refaz a lista e volta ao achado que estava selecionado, quando ele ainda existe.
    private func refreshNoteSearch() {
        let kept = currentResult
        search(for: query)
        if let kept, results.indices.contains(kept) { selectResult(kept) }
    }

    /// Onde a linha da lista diz que o achado está: a página (PDF), o capítulo (livro) ou a seção (nota).
    func place(of hit: PDFSearchHit) -> String {
        isBook || isNote
            ? hit.pageLabel
            : String(localized: "Página \(hit.pageLabel)", comment: "Onde está o achado da busca no PDF; o valor é a página")
    }
}
