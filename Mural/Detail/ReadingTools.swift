import Foundation
import Observation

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

/// Em que ponto está a busca no documento.
enum ReadingSearchPhase: Equatable, Sendable {
    case idle
    case searching
    case finished
}

/// As ferramentas de leitura da página de PDF aberta: o painel da direita (aberto ou não), o que ele mostra e o que o documento
/// entregou. Uma instância por janela, esvaziada a cada troca de página (`reset()`), como o `DetailZoomController`.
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
    /// A página (a partir de 0) em que a busca em andamento quer o primeiro achado escolhido; `nil` escolhe o primeiro do documento.
    @ObservationIgnored private var preferredPage: Int?
    @ObservationIgnored private var owner: ObjectIdentifier?

    var hasDocument: Bool { pageCount > 0 }

    var hasResults: Bool { !results.isEmpty }

    /// Dá para trocar entre uma e duas páginas: o documento abriu e a posição de leitura já foi restaurada.
    var canToggleTwoPages: Bool { hasDocument && !isRestoringPosition }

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
    }

    func detachPDF(owner: AnyObject) {
        guard self.owner == ObjectIdentifier(owner) else { return }
        commands = nil
        self.owner = nil
        setDocument(pageCount: 0)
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
        guard currentResult == nil, !hits.isEmpty else { return }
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
            return "Buscando…"
        case .finished where results.isEmpty:
            return "Nenhum resultado"
        case .searching, .finished:
            let total = resultsAreCapped ? "\(results.count)+" : "\(results.count)"
            return "\((currentResult ?? 0) + 1) de \(total)"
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
}
