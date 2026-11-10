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
        // O Preencher anima; as medidas esperam a largura da janela parar de mudar.
        _ = settledFrame(of: window)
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

    /// Cria uma nota longa e a deixa em leitura (coluna medida pela sonda `note-page-column`).
    @MainActor
    private func openLongNoteForReading(in app: XCUIApplication) -> XCUIElement {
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
        let column = app.descendants(matching: .any)["note-page-column"].firstMatch
        XCTAssertTrue(column.waitForExistence(timeout: 5), "a coluna de leitura da nota existe")
        return column
    }

    /// Com a janela alargada, a coluna de leitura da nota passa dos 600 pt de antes.
    @MainActor
    func testNoteColumnGrowsWithWideWindow() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let column = openLongNoteForReading(in: app)
        // A janela padrão (1240 pt) já é larga: a coluna passa dos 600 pt de antes sem precisar alargar.
        let initial = settledFrame(of: column).width
        attachScreenshot(of: app, named: "nota-1240")
        XCTAssertGreaterThan(initial, 600, "na janela padrão a coluna da nota já passa de 600 pt: \(initial)")

        // Alargar mais é opcional (depende da tela): se a janela crescer, a coluna acompanha, até o teto de 1.100 pt.
        let narrow = app.windows.firstMatch.frame.width
        let width = widenWindow(app)
        XCTContext.runActivity(named: "janela de \(narrow) para \(width) pt") { _ in }
        attachScreenshot(of: app, named: "nota-larga")
        let wide = settledFrame(of: column).width
        XCTContext.runActivity(named: "coluna da nota: \(initial) → \(wide) pt") { _ in }
        XCTAssertGreaterThan(wide, 600, "numa janela larga a coluna da nota passa de 600 pt: \(wide)")
        if width > narrow + 80 {
            XCTAssertGreaterThan(wide, initial, "com a janela mais larga a coluna cresce: \(initial) → \(wide)")
        }
    }

    /// ⌘= alarga a coluna da nota junto com a fonte; "Ajustar à largura" a leva à largura útil da página (ou ao teto de 240 %).
    @MainActor
    func testZoomWidensTheNoteColumn() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let column = openLongNoteForReading(in: app)
        // A janela no máximo que a tela deixar; a conta abaixo vale para qualquer largura.
        let windowWidth = widenWindow(app)
        // A escala gravada é a das preferências reais do app: parte do tamanho padrão do texto.
        app.typeKey("0", modifierFlags: .command)
        let base = settledFrame(of: column).width
        let usable = windowWidth - 2 * 40
        XCTAssertLessThanOrEqual(base, usable + 1, "a coluna nunca passa da largura útil")

        let pill = app.descendants(matching: .any)["detail-zoom-pill"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "a pílula de zoom aparece na página da nota")
        let fit = app.descendants(matching: .any)["detail-fit-width"].firstMatch
        XCTAssertTrue(fit.waitForExistence(timeout: 5), "a pílula tem Ajustar à largura")

        // Cada ⌘= multiplica fonte e coluna: a coluna cresce até a largura útil e não passa dela.
        app.typeKey("=", modifierFlags: .command)
        let stepped = settledFrame(of: column).width
        if base < usable - 1 {
            XCTAssertGreaterThan(stepped, base + 1, "⌘= alarga a coluna: \(base) → \(stepped)")
        }
        XCTAssertLessThanOrEqual(stepped, usable + 1)

        // Ajustar à largura: a coluna chega à largura útil (ou ao teto de 2,4 × a coluna de antes) e o botão se apaga.
        if fit.isEnabled { fit.click() }
        let fitted = settledFrame(of: column).width
        attachScreenshot(of: app, named: "nota-ajustada")
        XCTAssertEqual(fitted, min(usable, base * 2.4), accuracy: 24, "ajustada: \(fitted) pt em janela de \(windowWidth) pt")
        XCTAssertFalse(fit.isEnabled, "já ajustada, o botão se apaga")

        // ⌘0 volta ao tamanho padrão do texto e à coluna de antes.
        app.typeKey("0", modifierFlags: .command)
        XCTAssertEqual(settledFrame(of: column).width, base, accuracy: 2, "⌘0 devolve a coluna de antes")
    }

    /// ⌘= para no teto da foto, a pílula desabilita "Aproximar" e ⌘− volta a afastar.
    @MainActor
    func testCommandPlusStopsAtTheCeilingAndMinusComesBack() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        // Foto pequena: o teto (800 %) chega em poucos passos e o quadro fica leve.
        let url = try Self.makeStripedPNG(named: "foto-teto", width: 400, height: 300)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["foto-teto"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com arquivo de imagem deveria criar um cartão")
        card.click()
        let image = app.descendants(matching: .any)["detail-image"].firstMatch
        XCTAssertTrue(image.waitForExistence(timeout: 5), "a foto da página existe")
        let pill = app.descendants(matching: .any)["detail-zoom-pill"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "a pílula de zoom aparece na página da foto")
        let zoomIn = pill.buttons["Aproximar"]
        let zoomOut = pill.buttons["Afastar"]
        XCTAssertTrue(zoomIn.isEnabled, "no ajuste ainda dá para aproximar")
        XCTAssertFalse(zoomOut.isEnabled, "no ajuste não há para onde afastar")

        var previous = settledFrame(of: image).width
        var reachedCeiling = false
        for _ in 0..<20 {
            app.typeKey("=", modifierFlags: .command)
            let current = settledFrame(of: image).width
            if current <= previous + 1 {
                reachedCeiling = true
                break
            }
            previous = current
        }
        XCTAssertTrue(reachedCeiling, "⌘= deveria parar de ampliar em algum passo")
        let ceiling = previous
        XCTAssertFalse(zoomIn.isEnabled, "no teto a pílula desabilita Aproximar")
        XCTAssertTrue(zoomOut.isEnabled, "no teto ainda dá para afastar")
        app.typeKey("=", modifierFlags: .command)
        XCTAssertEqual(settledFrame(of: image).width, ceiling, accuracy: 1, "além do teto nada muda")

        app.typeKey("-", modifierFlags: .command)
        let back = settledFrame(of: image).width
        XCTAssertLessThan(back, ceiling - 1, "⌘− volta a afastar: \(ceiling) → \(back)")
        XCTAssertTrue(zoomIn.isEnabled, "depois de afastar, Aproximar volta a ficar disponível")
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

    /// Menu de contexto Tamanho ▸ Média: a imagem da nota vai a 50 % (rótulo e largura), e ⌘Z a devolve a 100 %.
    @MainActor
    func testNoteImageSizeMenuHalvesTheImageAndUndoRestoresIt() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        app.buttons["Card de texto"].firstMatch.click()
        app.typeText("Imagem na nota")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.textViews["Texto da nota em Markdown"].waitForExistence(timeout: 5), "o foco vai para o corpo")
        app.typeText("Texto antes da imagem.")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(app.buttons["Editar"].firstMatch.waitForExistence(timeout: 5), "a nota volta para a leitura")

        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 640, pixelsHigh: 360, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 640 * 4, bitsPerPixel: 32))
        let pixels = try XCTUnwrap(rep.bitmapData)
        for index in 0..<(640 * 360) {
            pixels[index * 4] = 20
            pixels[index * 4 + 1] = 90
            pixels[index * 4 + 2] = 220
            pixels[index * 4 + 3] = 255
        }
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        app.typeKey("v", modifierFlags: .command)

        let full = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Imagem colada'")).firstMatch
        XCTAssertTrue(full.waitForExistence(timeout: 10), "a imagem colada aparece na página, na largura toda")
        let fullWidth = settledFrame(of: full).width
        attachScreenshot(of: app, named: "imagem-100")
        XCTAssertGreaterThan(fullWidth, 200)

        full.rightClick()
        app.menuItems["Tamanho"].firstMatch.click()
        app.menuItems["Média (50 %)"].firstMatch.click()
        let half = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Imagem colada, 50 % da largura'")).firstMatch
        XCTAssertTrue(half.waitForExistence(timeout: 5), "o rótulo diz 50 % da largura")
        XCTAssertEqual(settledFrame(of: half).width, fullWidth / 2, accuracy: 3, "a imagem ocupa metade da coluna")
        attachScreenshot(of: app, named: "imagem-50")

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(full.waitForExistence(timeout: 5), "⌘Z devolve a imagem à largura toda")
        XCTAssertEqual(settledFrame(of: full).width, fullWidth, accuracy: 3)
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
