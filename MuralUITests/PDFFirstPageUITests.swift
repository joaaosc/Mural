import AppKit
import XCTest

/// Ao abrir um cartão de PDF, a primeira página aparece com o texto do alto à vista. O ajuste automático deixava o PDF dezenas
/// de pontos abaixo do topo da página 1 e a página parecia em branco até a busca ou a troca de modo moverem a rolagem.
final class PDFFirstPageUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPDFOpensWithFirstPageTextVisible() throws {
        let app = XCUIApplication()
        app.terminate()
        // Aparência clara fixa: em volta da página o fundo fica claro, e os pixels escuros contados são só o texto do PDF.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting", "-appAppearance", "light"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        openExampleBoard(app)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([try Self.makePDF() as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["primeira-pagina-pdf"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "⌘V com o PDF cria o cartão")
        card.click()
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 5), "a página do PDF abre")
        let loading = app.staticTexts["Carregando PDF…"].firstMatch
        XCTAssertTrue(loading.waitForNonExistence(timeout: 10), "o aviso de carga some")
        // O botão de duas páginas espera a posição de leitura ser resolvida: habilitado, o PDF está montado.
        let twoPages = app.buttons["detail-two-pages"].firstMatch
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: twoPages)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 10), .completed, "o PDF termina de montar")
        let pill = app.descendants(matching: .any)["detail-zoom-pill"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "a pílula de zoom do PDF existe")

        // O desenho da página não tem sinal observável: a captura é refeita até o texto aparecer, por até 3 s.
        let window = app.windows.firstMatch
        var shot = window.screenshot()
        var dark = 0
        for attempt in 0..<7 {
            if attempt > 0 {
                _ = XCTWaiter.wait(for: [XCTestExpectation(description: "o PDF desenha")], timeout: 0.5)
                shot = window.screenshot()
            }
            dark = Self.darkPixels(
                in: shot.image, windowWidth: window.frame.width, region: Self.pageRegion(window: window.frame, pill: pill.frame))
            if dark >= Self.minimumDarkPixels { break }
        }
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "pdf-primeira-pagina"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertGreaterThanOrEqual(
            dark, Self.minimumDarkPixels, "a página 1 abriu sem o texto do alto à vista (\(dark) pixels escuros na área da página)")
    }

    /// A linha do alto ocupa milhares de pixels escuros; a página em branco, nenhum.
    private static let minimumDarkPixels = 500

    /// A faixa da página abaixo da pílula de zoom e acima da barra de ações, longe das bordas da página (sombra), em pontos a
    /// partir do canto de cima da janela.
    private static func pageRegion(window: CGRect, pill: CGRect) -> CGRect {
        let top = pill.maxY - window.minY + 16
        return CGRect(x: window.width * 0.15, y: top, width: window.width * 0.7, height: window.height - 100 - top)
    }

    /// Pixels com luminância abaixo de 40 % na região (pontos da janela, origem no alto), lidos da captura em qualquer escala.
    private static func darkPixels(in image: NSImage, windowWidth: CGFloat, region: CGRect) -> Int {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil), windowWidth > 0 else { return 0 }
        let scale = CGFloat(cgImage.width) / windowWidth
        let pixels = CGRect(x: region.minX * scale, y: region.minY * scale, width: region.width * scale, height: region.height * scale)
            .integral
        guard let crop = cgImage.cropping(to: pixels) else { return 0 }
        let width = crop.width
        let height = crop.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(crop, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return 0 }
        var count = 0
        for offset in stride(from: 0, to: data.count, by: 4) {
            let luminance = 0.299 * Double(data[offset]) + 0.587 * Double(data[offset + 1]) + 0.114 * Double(data[offset + 2])
            if data[offset + 3] > 128, luminance < 0.4 * 255 { count += 1 }
        }
        return count
    }

    /// O mural de exemplo à frente, como nos outros testes de cartão.
    @MainActor
    private func openExampleBoard(_ app: XCUIApplication) {
        let exampleCard = app.buttons["The Cottage"].firstMatch
        guard !exampleCard.waitForExistence(timeout: 2) else { return }
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo aparece na barra lateral")
        draftEntry.click()
        XCTAssertTrue(exampleCard.waitForExistence(timeout: 10), "o rascunho de exemplo abre no mural")
        app.buttons["murals-sidebar-button"].firstMatch.click()
        XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
    }

    /// Três páginas; na primeira, uma linha grande e escura colada no alto (até ~70 pt do topo) e nada abaixo dela: deslocado
    /// para baixo, o quadro mostra só branco.
    private static func makePDF() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("primeira-pagina-pdf.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw NSError(domain: "PDFFirstPageUITests", code: 1, userInfo: [NSLocalizedDescriptionKey: "PDF de teste não criado"])
        }
        let pages = ["PRIMEIRA PÁGINA", "Segunda página", "Terceira página"]
        for text in pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(
                in: CGRect(x: 72, y: 792 - 36 - 40, width: 468, height: 40),
                withAttributes: [.font: NSFont.boldSystemFont(ofSize: 28), .foregroundColor: NSColor.black])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return url
    }
}
