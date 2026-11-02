import AppKit
import XCTest

/// A página do cartão em janela larga (a coluna acompanha a largura) e o zoom da página (⌘= numa foto aberta).
final class DetailPageUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launch()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        app.assertDefaultWindowSize()
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        return app
    }

    /// Sem abas, a janela abre com a barra lateral de murais: abre o rascunho de exemplo e fecha a barra, como em `MuralUITests`.
    @MainActor
    private func openExampleBoardIfNeeded(in app: XCUIApplication) {
        let exampleCard = app.buttons["The Cottage"].firstMatch
        let back = app.buttons["Voltar"].firstMatch
        if exampleCard.waitForExistence(timeout: 2) || back.exists { return }
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(exampleCard.waitForExistence(timeout: 10), "o rascunho de exemplo deveria abrir no mural")
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5), "o botão da barra lateral fica ao lado dos semáforos")
        sidebarButton.click()
        XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
    }

    /// Alarga a janela pelo Janela › Preencher do macOS, achado pelo seletor do item (`_zoomFill:`), que vale em qualquer
    /// idioma do sistema. Devolve a largura alcançada: a tela inteira menos o Dock.
    @MainActor
    @discardableResult
    private func widenWindow(_ app: XCUIApplication) -> CGFloat {
        let window = app.windows.firstMatch
        let before = window.frame.width
        app.activate()
        // A barra de menus fica oculta até o ponteiro chegar ao topo da tela.
        app.menuBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: "_zoomFill:").firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o menu Janela tem o Preencher")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "o menu deveria aparecer no topo da tela")
        menu.click()
        app.menuItems["_zoomFill:"].firstMatch.click()
        let grew = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in window.frame.width > before + 1 }, object: nil)
        _ = XCTWaiter.wait(for: [grew], timeout: 5)
        // O Preencher anima; a captura e as medidas esperam a janela parar.
        Thread.sleep(forTimeInterval: 0.8)
        // Ponteiro num canto vazio: longe da pílula de ações (embaixo, no meio) e da de zoom (em cima, à direita).
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.6)).hover()
        return window.frame.width
    }

    @MainActor
    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// O quadro do elemento depois que parou de mudar (duas leituras iguais seguidas, até 3 s).
    @MainActor
    private func settledFrame(of element: XCUIElement) -> CGRect {
        var last = element.frame
        for _ in 0..<30 {
            Thread.sleep(forTimeInterval: 0.1)
            let current = element.frame
            if current == last { return current }
            last = current
        }
        return last
    }

    /// Com a janela alargada, a coluna de leitura da nota passa dos 600 pt de antes.
    @MainActor
    func testNoteColumnGrowsWithWideWindow() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Card de texto"].firstMatch.click()
        app.typeText("Coluna larga")
        app.typeKey(.return, modifierFlags: [])
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5), "o foco vai para o corpo da nota")
        let paragraph =
            "Uma página de leitura que acompanha a largura da janela deixa as linhas mais longas em telas grandes, "
            + "sem passar do limite confortável para os olhos. "
        app.typeText(paragraph + paragraph + "\n\n" + paragraph + paragraph + paragraph + "\n\n" + paragraph)
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(app.buttons["Editar"].firstMatch.waitForExistence(timeout: 5), "a nota volta para a leitura")
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot(of: app, named: "nota-1240")

        let narrow = app.windows.firstMatch.frame.width
        let width = widenWindow(app)
        XCTContext.runActivity(named: "janela alargada de \(narrow) para \(width) pt") { _ in }
        attachScreenshot(of: app, named: "nota-larga")
        XCTAssertGreaterThan(width, narrow, "o Preencher alarga a janela")

        let column = app.descendants(matching: .any)["note-page-column"].firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 5), "a coluna de leitura da nota existe")
        let frame = settledFrame(of: column)
        XCTContext.runActivity(named: "coluna da nota: \(frame.width) pt") { _ in }
        XCTAssertGreaterThan(frame.width, 600, "numa janela larga a coluna da nota passa de 600 pt: \(frame)")
    }

    /// ⌘= numa foto aberta aumenta o quadro da imagem; a pílula de zoom aparece no alto da página.
    @MainActor
    func testCommandPlusEnlargesOpenPhoto() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let url = try Self.makeStripedPNG(named: "foto-zoom", width: 1600, height: 1200)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["foto-zoom"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com arquivo de imagem deveria criar um cartão")
        card.click()
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 5), "a página da foto abre")
        Thread.sleep(forTimeInterval: 0.8)

        let width = widenWindow(app)
        XCTContext.runActivity(named: "janela alargada para \(width) pt") { _ in }
        attachScreenshot(of: app, named: "foto-larga")

        let image = app.descendants(matching: .any)["detail-image"].firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 5), "a foto da página existe")
        let before = settledFrame(of: image)
        let pill = app.descendants(matching: .any)["detail-zoom-pill"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "a pílula de zoom aparece na página da foto")
        let shot = XCTAttachment(screenshot: pill.screenshot())
        shot.name = "pilula-zoom"
        shot.lifetime = .keepAlways
        add(shot)

        app.typeKey("=", modifierFlags: .command)
        app.typeKey("=", modifierFlags: .command)
        let after = settledFrame(of: image)
        XCTAssertGreaterThan(after.width, before.width + 1, "⌘= amplia a foto: \(before) → \(after)")
        XCTAssertGreaterThan(after.height, before.height + 1, "⌘= amplia a foto: \(before) → \(after)")
        attachScreenshot(of: app, named: "foto-ampliada")

        // ⌘0 volta a foto ao tamanho real (100 %): 1600 pixels viram 1600 pontos.
        app.typeKey("0", modifierFlags: .command)
        let actual = settledFrame(of: image)
        XCTAssertEqual(actual.width, 1600, accuracy: 2, "⌘0 mostra a foto em 100 %: \(actual)")
    }

    /// PNG listrado gerado no teste (as listras deixam o zoom visível na captura); nenhuma imagem é versionada.
    private static func makeStripedPNG(named name: String, width: Int, height: Int) throws -> URL {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: width * 4, bitsPerPixel: 32))
        let pixels = try XCTUnwrap(rep.bitmapData)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let stripe = ((x / 40) + (y / 40)).isMultiple(of: 2)
                pixels[offset] = stripe ? 255 : 90
                pixels[offset + 1] = stripe ? 148 : 87
                pixels[offset + 2] = stripe ? 0 : 214
                pixels[offset + 3] = 255
            }
        }
        let data = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).png")
        try data.write(to: url)
        return url
    }
}
