import AppKit
import PDFKit

/// Uma busca assíncrona no documento (`beginFindString`), ignorando maiúsculas e acentos. Um objeto por consulta: ao trocar o
/// texto, a busca velha é cancelada (`cancel()`) e outra começa.
///
/// Medido no PDFKit: os avisos chegam todos no ator principal; `cancelFindString()` avisa o fim ali dentro, na hora; e começar
/// outra busca sem cancelar a primeira não a interrompe. Por isso quem cancela tira o delegado antes (o fim do cancelamento não
/// pode contar como fim da busca) e o teto de achados também usa o cancelamento.
final class PDFDocumentSearch: NSObject, PDFDocumentDelegate {
    /// Teto de achados guardados; passando dele a busca para e `isCapped` fica ligado.
    static let maxResults = 500

    private static let options: NSString.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    private static let highlightColor = NSColor.systemYellow.withAlphaComponent(0.5)

    let query: String
    private let document: PDFDocument
    private let limit: Int

    /// Os achados em ordem de página, para realçar (`highlightedSelections`) e levar o documento até o escolhido.
    private(set) var selections: [PDFSelection] = []
    /// O mesmo, em valores simples, para a lista do painel.
    private(set) var hits: [PDFSearchHit] = []
    /// A busca chegou ao fim, ou parou no teto.
    private(set) var isFinished = false
    /// Havia mais achados que o teto.
    private(set) var isCapped = false

    private var isRunning = false
    /// O texto de cada página com achado, lido uma vez só: `PDFPage.string` custa a cada chamada.
    private var pageTexts: [Int: NSString] = [:]

    /// Avisado a cada achado e no fim.
    var onChange: (() -> Void)?

    init(document: PDFDocument, query: String, limit: Int = PDFDocumentSearch.maxResults) {
        self.document = document
        self.query = query
        self.limit = limit
        super.init()
    }

    func start() {
        guard !isRunning, !isFinished else { return }
        isRunning = true
        document.delegate = self
        document.beginFindString(query, withOptions: Self.options)
    }

    /// Para a busca sem avisar ninguém: o que chegou até aqui fica em `selections` e `hits`, e `isFinished` continua falso.
    func cancel() {
        guard isRunning else { return }
        isRunning = false
        if document.delegate === self { document.delegate = nil }
        document.cancelFindString()
    }

    // MARK: PDFDocumentDelegate

    func didMatchString(_ instance: PDFSelection) {
        guard isRunning else { return }
        guard selections.count < limit else {
            // Um achado além do teto: há mais do que cabe, e a busca para aqui.
            isCapped = true
            finish()
            document.cancelFindString()
            return
        }
        guard let page = instance.pages.first else { return }
        let pageIndex = document.index(for: page)
        guard (0..<document.pageCount).contains(pageIndex) else { return }
        instance.color = Self.highlightColor
        selections.append(instance)
        hits.append(
            PDFSearchHit(
                id: hits.count, pageIndex: pageIndex, pageLabel: page.label ?? "\(pageIndex + 1)",
                snippet: PDFSearchHit.snippet(in: text(ofPage: page, at: pageIndex), around: instance.range(at: 0, on: page))))
        onChange?()
    }

    func documentDidEndDocumentFind(_ notification: Notification) {
        finish()
    }

    private func finish() {
        guard isRunning else { return }
        isRunning = false
        isFinished = true
        if document.delegate === self { document.delegate = nil }
        onChange?()
    }

    private func text(ofPage page: PDFPage, at index: Int) -> NSString {
        if let cached = pageTexts[index] { return cached }
        let text = (page.string ?? "") as NSString
        pageTexts[index] = text
        return text
    }
}
