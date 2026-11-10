import Foundation
import Observation

/// Comandos que o `PDFKitView` entrega às ferramentas de leitura ao montar. O `PDFView` é do AppKit e fica com o `PDFKitView`,
/// como acontece com os do zoom (`PDFZoomCommands`).
struct PDFReadingCommands {
    /// Leva o PDF à página, contada a partir de 0.
    var goToPage: (Int) -> Void
}

/// As ferramentas de leitura da página de PDF aberta: o painel da direita (aberto ou não), o que ele mostra e o que o documento
/// entregou. Uma instância por janela, esvaziada a cada troca de página (`reset()`), como o `DetailZoomController`.
@MainActor
@Observable
final class ReadingTools {
    /// O painel está à mostra.
    private(set) var isPanelOpen = false

    /// Total de páginas do PDF aberto; 0 enquanto ele carrega ou quando não abriu.
    private(set) var pageCount = 0

    @ObservationIgnored private var commands: PDFReadingCommands?
    @ObservationIgnored private var owner: ObjectIdentifier?

    var hasDocument: Bool { pageCount > 0 }

    // MARK: Painel

    func togglePanel() {
        if isPanelOpen { close() } else { open() }
    }

    func open() {
        isPanelOpen = true
    }

    func close() {
        isPanelOpen = false
    }

    /// Outra página abriu (ou a de PDF fechou): o painel volta fechado. O que veio do documento (`pageCount`) não é tocado, porque
    /// pode já ser o do PDF novo; quem o zera é `detachPDF`.
    func reset() {
        close()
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
        pageCount = 0
    }

    /// O documento chegou (ou saiu): o painel mostra as páginas dele.
    func setDocument(pageCount: Int) {
        let count = max(0, pageCount)
        if self.pageCount != count { self.pageCount = count }
    }

    func goToPage(_ index: Int) {
        guard (0..<pageCount).contains(index) else { return }
        commands?.goToPage(index)
    }
}
