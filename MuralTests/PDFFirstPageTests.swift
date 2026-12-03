import AppKit
import PDFKit
import SwiftUI
import Testing

@testable import Mural

/// Um PDF sem posição de leitura salva abre no alto da primeira página. O ajuste automático, ligado antes de o documento
/// chegar, amplia o documento em torno do centro do quadro e o deixava abaixo do topo da página 1 (92 pt nesta janela; mais
/// numa escala maior): a linha de texto do alto ficava acima do quadro e a página parecia em branco.
@MainActor
@Suite("Primeira página do PDF ao abrir")
struct PDFFirstPageTests {
    @Test("Sem posição salva, o PDF abre com o topo da primeira página no alto do quadro")
    func opensAtTopOfFirstPage() async throws {
        let document = try PDFReadingFixtures.document(pages: [
            "Primeira página sobre o Buvard: um mural para guardar ideias.", "Segunda página", "Terceira página",
        ])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("primeira-\(UUID().uuidString).pdf")
        #expect(document.write(to: url))
        defer { try? FileManager.default.removeItem(at: url) }
        let suiteName = "PDFFirstPageTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { UserDefaults().removePersistentDomain(forName: suiteName) }
        let zoom = DetailZoomController(defaults: defaults)
        zoom.target = .pdf
        let reading = ReadingTools()
        // A página de PDF de verdade (SwiftUI, `PDFKitView`, carga fora do ator principal) numa janela do tamanho da de teste.
        let host = NSHostingView(
            rootView: PDFDetailView(itemID: UUID(), url: url, session: nil).environment(zoom).environment(reading))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1240, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        defer {
            window.orderOut(nil)
            window.contentView = nil
        }

        func pump() async throws {
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        // Montado quando o documento chegou e a posição foi resolvida (o botão de duas páginas espera isso), até 5 s.
        var pdfView: PDFView?
        var tries = 0
        while pdfView?.document == nil || !reading.canToggleTwoPages, tries < 100 {
            try await pump()
            pdfView = Self.findPDFView(in: host)
            tries += 1
        }
        let view = try #require(pdfView)
        let firstPage = try #require(view.document?.page(at: 0), "o documento não chegou ao PDFView")
        // O PDFKit amplia depois de instalar o documento: dá tempo de o ajuste assentar antes de medir.
        for _ in 0..<10 { try await pump() }

        let pageTop = firstPage.bounds(for: .mediaBox).maxY
        let destination = try #require(view.currentDestination)
        #expect(view.autoScales, "o PDF abre ajustado à largura")
        #expect(destination.page == firstPage, "o PDF abre na primeira página")
        // `currentDestination` é o ponto da página no alto do quadro: abaixo do topo, a linha de cima fica escondida.
        #expect(
            destination.point.y >= pageTop - 1,
            "o alto do quadro mostra a página 1 em y=\(destination.point.y), \(pageTop - destination.point.y) pt abaixo do topo")
    }

    private static func findPDFView(in view: NSView) -> PDFView? {
        if let pdf = view as? PDFView { return pdf }
        for child in view.subviews {
            if let found = findPDFView(in: child) { return found }
        }
        return nil
    }
}
