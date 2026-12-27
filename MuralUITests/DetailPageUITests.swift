import AppKit
import XCTest

/// A página do cartão em janela larga (a coluna acompanha a largura) e o zoom da página (⌘= numa foto aberta).
final class DetailPageUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(preferences: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + preferences
        app.launchInPortuguese()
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
        app.buttons["Nota"].firstMatch.click()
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

    /// Com a nota em edição, ⌘= aparece na pílula (120 % depois de dois passos), a letra do editor cresce e o teclado continua no
    /// campo: digitar depois do zoom ainda entra no corpo.
    @MainActor
    func testZoomWorksWhileEditingTheNote() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        // `detailTextScale` é a preferência real do app: ⌘0 devolve o padrão em qualquer desfecho.
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning else { return }
            app.typeKey("0", modifierFlags: .command)
        }
        app.buttons["Nota"].firstMatch.click()
        app.typeText("Zoom na edição")
        app.typeKey(.return, modifierFlags: [])
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5), "o foco vai para o corpo da nota")
        app.typeText("antes")
        app.typeKey("0", modifierFlags: .command)

        let pill = app.descendants(matching: .any)["detail-zoom-pill"].firstMatch
        XCTAssertTrue(pill.waitForExistence(timeout: 5), "a pílula de zoom aparece também com a nota em edição")
        let scale = pill.buttons["Tamanho padrão do texto"].firstMatch
        app.typeKey("=", modifierFlags: .command)
        app.typeKey("=", modifierFlags: .command)
        let predicate = NSPredicate(format: "value CONTAINS %@", "120")
        expectation(for: predicate, evaluatedWith: scale)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(body.exists, "o editor continua na página")
        app.typeText("depois")
        XCTAssertEqual(body.value as? String, "antesdepois", "o teclado continuou no corpo da nota")
        attachScreenshot(of: app, named: "nota-edicao-zoom-120")
        app.typeKey(.return, modifierFlags: .command)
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
        // `detailTextScale` é a preferência real do app: ⌘0, com a página aberta, a devolve ao padrão em qualquer desfecho.
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning else { return }
            app.typeKey("0", modifierFlags: .command)
        }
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
        app.buttons["Nota"].firstMatch.click()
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

    // MARK: Leitura de PDF (painel à direita, busca e duas páginas)

    /// Cola um PDF de três páginas com sumário e abre a página dele. Os termos: "mural" aparece duas vezes (páginas 1 e 2).
    @MainActor
    private func openReadingPDF(in app: XCUIApplication) throws {
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let url = try Self.makeReadingPDF(named: "leitura-pdf")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["leitura-pdf"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com arquivo PDF deveria criar um cartão")
        card.click()
        XCTAssertTrue(app.buttons["Voltar"].firstMatch.waitForExistence(timeout: 5), "a página do PDF abre")
        XCTAssertTrue(
            app.descendants(matching: .any)["detail-zoom-pill"].firstMatch.waitForExistence(timeout: 5),
            "a pílula de zoom aparece na página do PDF")
    }

    /// O painel de leitura abre à direita pelo botão da pílula, e uma linha do sumário leva o PDF à página dela.
    /// Não rodado nesta frente: o "leva à página" só se confere pelas capturas anexadas (o PDFView não expõe a página atual).
    @MainActor
    func testReadingPanelOpensOnTheRightAndOutlineGoesToPage() throws {
        let app = launch()
        try openReadingPDF(in: app)
        let toggle = app.buttons["detail-panel-toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "a pílula do PDF tem o botão do painel de leitura")
        XCTAssertEqual(toggle.label, "Mostrar painel de leitura")
        toggle.click()

        let panel = app.descendants(matching: .any)["reading-panel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 5), "o painel de leitura abre")
        let window = app.windows.firstMatch
        XCTAssertGreaterThan(settledFrame(of: panel).midX, window.frame.midX, "o painel fica à direita")
        XCTAssertEqual(app.buttons["detail-panel-toggle"].firstMatch.label, "Ocultar painel de leitura")
        attachScreenshot(of: app, named: "painel-leitura-aberto")

        let thirdChapter = app.buttons["reading-outline-row-2"].firstMatch
        XCTAssertTrue(thirdChapter.waitForExistence(timeout: 5), "o sumário lista os três capítulos")
        XCTAssertTrue(thirdChapter.label.contains("Terceira"), "a linha traz o título: \(thirdChapter.label)")
        thirdChapter.click()
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot(of: app, named: "painel-leitura-pagina-3")

        // ⌃⌘I fecha o painel.
        app.typeKey("i", modifierFlags: [.command, .control])
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5), "⌃⌘I oculta o painel")
    }

    /// ⌘F abre o painel na aba Busca com o campo focado; o contador mostra "1 de 2" e ⌘G e ⇧⌘G andam entre os achados.
    /// Não rodado nesta frente.
    @MainActor
    func testFindInPDFShowsTheCountAndStepsThroughMatches() throws {
        let app = launch()
        try openReadingPDF(in: app)
        app.typeKey("f", modifierFlags: .command)
        let field = app.textFields["reading-search-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "⌘F abre o painel na aba Busca")
        // O foco pedido durante a animação é pedido de novo ~350 ms depois: espera assentar antes de digitar.
        Thread.sleep(forTimeInterval: 0.7)
        app.typeText("MURAL")

        let count = app.descendants(matching: .any)["reading-search-count"].firstMatch
        let found = NSPredicate(format: "label == %@", "1 de 2")
        let foundExpectation = XCTNSPredicateExpectation(predicate: found, object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [foundExpectation], timeout: 8), .completed, "contador: \(count.label)")
        XCTAssertTrue(app.buttons["reading-search-row-0"].firstMatch.exists, "cada achado vira uma linha")
        XCTAssertTrue(app.buttons["reading-search-row-1"].firstMatch.exists)
        attachScreenshot(of: app, named: "busca-pdf")

        app.typeKey("g", modifierFlags: .command)
        let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2 de 2"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 5), .completed, "⌘G vai ao segundo: \(count.label)")
        app.typeKey("g", modifierFlags: [.command, .shift])
        let first = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1 de 2"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [first], timeout: 5), .completed, "⇧⌘G volta ao primeiro: \(count.label)")
    }

    /// Duas páginas: o botão da pílula troca o rótulo, o PDF segue na página onde estava e a preferência é devolvida ao fim.
    /// Não rodado nesta frente: a página atual só se confere pelas capturas anexadas.
    @MainActor
    func testTwoPagesButtonKeepsThePage() throws {
        let app = launch()
        try openReadingPDF(in: app)
        let toggle = app.buttons["detail-two-pages"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "a pílula do PDF tem o botão de duas páginas")
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 8), .completed, "o botão espera a posição ser restaurada")
        XCTAssertEqual(toggle.label, "Mostrar duas páginas")

        // Vai à página 3 pelo sumário e então troca de modo.
        app.buttons["detail-panel-toggle"].firstMatch.click()
        let thirdChapter = app.buttons["reading-outline-row-2"].firstMatch
        XCTAssertTrue(thirdChapter.waitForExistence(timeout: 5))
        thirdChapter.click()
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot(of: app, named: "uma-pagina-na-3")

        toggle.click()
        // `pdfTwoPages` é a preferência real do app: se o teste cair com duas páginas ligadas, o botão volta a uma em qualquer desfecho.
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning, toggle.exists, toggle.isEnabled, toggle.label == "Mostrar uma página" else { return }
            toggle.click()
        }
        let twoPages = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Mostrar uma página"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [twoPages], timeout: 5), .completed, "duas páginas ligadas: \(toggle.label)")
        Thread.sleep(forTimeInterval: 0.8)
        attachScreenshot(of: app, named: "duas-paginas-na-3")

        // Devolve a preferência global ao que era.
        toggle.click()
        let onePage = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Mostrar duas páginas"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [onePage], timeout: 5), .completed, "uma página de novo: \(toggle.label)")
    }

    /// Destacar: seleciona o texto do PDF, ⌃⌘H destaca, a aba Destaques lista o trecho, o destaque continua depois de fechar e
    /// reabrir a página, e ⌘Z o tira. A seleção é o ⌘A do próprio PDF (texto de todas as páginas, um destaque por página): o
    /// arrasto dependeria de onde o PDFKit põe o texto na janela.
    @MainActor
    func testHighlightSelectionListsItSurvivesReopenAndUndoRemovesIt() throws {
        let app = launch()
        try openReadingPDF(in: app)
        let window = app.windows.firstMatch
        // Clique no meio da página para o PDF ficar com o teclado; então ⌘A seleciona o texto dele.
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).click()
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("h", modifierFlags: [.command, .control])

        app.buttons["detail-panel-toggle"].firstMatch.click()
        let tab = app.buttons["reading-panel-tab-highlights"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "o painel tem a aba Destaques")
        tab.click()
        let firstRow = app.buttons["reading-highlight-row-0"].firstMatch
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5), "o trecho destacado vira uma linha da aba")
        XCTAssertTrue(firstRow.label.contains("Primeira página"), "a linha traz o trecho: \(firstRow.label)")
        XCTAssertTrue(firstRow.label.contains("amarelo"), "a cor padrão é o amarelo: \(firstRow.label)")
        // A linha leva o PDF ao trecho: a captura mostra a cor pintada na página.
        firstRow.click()
        Thread.sleep(forTimeInterval: 0.6)
        attachScreenshot(of: app, named: "destaques-lista")

        // Fecha a página e abre de novo: o destaque mora no mural.
        app.buttons["Voltar"].firstMatch.click()
        let card = app.buttons["leitura-pdf"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "de volta ao mural")
        card.click()
        let toggle = app.buttons["detail-panel-toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "a página do PDF abre de novo")
        toggle.click()
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        tab.click()
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5), "o destaque continua depois de reabrir")
        attachScreenshot(of: app, named: "destaques-reaberto")

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(firstRow.waitForNonExistence(timeout: 5), "⌘Z tira o destaque")
        XCTAssertTrue(
            app.descendants(matching: .any)["reading-highlights-empty"].firstMatch.waitForExistence(timeout: 5),
            "a aba vazia ensina o gesto")
    }

    /// Um livro colado (a pasta `.epub` do app Livros) abre no leitor, vira a página pelo botão e pela seta (o indicador muda)
    /// e, fechado e aberto de novo, volta à mesma página.
    @MainActor
    func testBookOpensTurnsThePageAndReopensOnIt() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let url = try Self.makeBookFolder(named: "leitor-livro")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["Livro, Livro do Leitor"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "⌘V com a pasta .epub deveria criar um cartão de livro")
        card.click()

        let indicator = app.descendants(matching: .any)["book-page-indicator"].firstMatch
        let opened = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "Capítulo 1 de 2 · página 1 de "), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [opened], timeout: 10), .completed, "o livro abre no começo: \(indicator.label)")
        let firstLabel = indicator.label

        app.buttons["book-next-page"].firstMatch.click()
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", firstLabel), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [turned], timeout: 5), .completed, "o botão vira a página: \(indicator.label)")
        let secondLabel = indicator.label
        XCTAssertTrue(secondLabel.hasPrefix("Capítulo 1 de 2 · página "), secondLabel)

        app.typeKey(.rightArrow, modifierFlags: [])
        let arrowed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", secondLabel), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [arrowed], timeout: 5), .completed, "a seta vira a página: \(indicator.label)")
        let readingLabel = indicator.label
        attachScreenshot(of: app, named: "livro-virado")

        app.buttons["Voltar"].firstMatch.click()
        XCTAssertTrue(card.waitForExistence(timeout: 5), "o cartão do livro volta ao mural")
        card.click()
        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", readingLabel), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 10), .completed, "reabre na mesma página: \(indicator.label)")
        attachScreenshot(of: app, named: "livro-reaberto")
    }

    /// O painel de leitura do livro (⌃⌘I): o sumário marca o capítulo atual, leva ao capítulo e recolhe o nível; a busca (⌘F) conta os
    /// achados e escolher um leva ao capítulo dele; o livro não tem a aba Destaques.
    @MainActor
    func testBookPanelShowsOutlineAndSearches() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let url = try Self.makeBookFolder(named: "leitor-livro-painel")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["Livro, Livro do Leitor"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "⌘V com a pasta .epub deveria criar um cartão de livro")
        card.click()
        let indicator = app.descendants(matching: .any)["book-page-indicator"].firstMatch
        let opened = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "Capítulo 1 de 2 · página 1 de "), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [opened], timeout: 10), .completed, "o livro abre no começo: \(indicator.label)")

        // O painel abre pelo atalho (o botão da pílula é só do PDF) e tem as abas do livro, sem Destaques.
        app.typeKey("i", modifierFlags: [.command, .control])
        XCTAssertTrue(app.descendants(matching: .any)["reading-panel"].firstMatch.waitForExistence(timeout: 5), "⌃⌘I abre o painel")
        XCTAssertTrue(app.buttons["reading-panel-tab-outline"].firstMatch.exists)
        XCTAssertTrue(app.buttons["reading-panel-tab-search"].firstMatch.exists)
        XCTAssertFalse(app.buttons["reading-panel-tab-highlights"].firstMatch.exists, "destaques de livro ficam para depois")

        // Sumário: a linha do capítulo 1 está marcada; clicar na do capítulo 2 leva a ele e passa a marca.
        let first = app.buttons["reading-outline-row-0"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "o sumário do livro lista as linhas")
        XCTAssertEqual(first.label, "Capítulo um, selecionado")
        app.buttons["reading-outline-row-2"].firstMatch.click()
        let atChapterTwo = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "Capítulo 2 de 2 · página "), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [atChapterTwo], timeout: 10), .completed, "a linha leva ao capítulo: \(indicator.label)")
        let marked = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Capítulo dois, selecionado"),
            object: app.buttons["reading-outline-row-2"].firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [marked], timeout: 5), .completed, "a marca acompanha o capítulo")

        // Recolher o nível esconde a linha filha; abrir devolve.
        let toggle = app.buttons["reading-outline-toggle-0"].firstMatch
        XCTAssertEqual(toggle.label, "Recolher Capítulo um")
        toggle.click()
        XCTAssertTrue(app.buttons["reading-outline-row-1"].firstMatch.waitForNonExistence(timeout: 5), "recolher esconde a filha")
        XCTAssertEqual(app.buttons["reading-outline-toggle-0"].firstMatch.label, "Expandir Capítulo um")
        app.buttons["reading-outline-toggle-0"].firstMatch.click()
        XCTAssertTrue(app.buttons["reading-outline-row-1"].firstMatch.waitForExistence(timeout: 5), "expandir devolve a filha")

        // Busca: ⌘F no livro abre a aba, a palavra só existe no capítulo 2 (a leitura volta ao 1 antes, para provar a viagem).
        app.buttons["reading-outline-row-0"].firstMatch.click()
        let backAtOne = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "Capítulo 1 de 2 · página "), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [backAtOne], timeout: 10), .completed, "volta ao capítulo 1: \(indicator.label)")
        app.typeKey("f", modifierFlags: .command)
        let field = app.textFields["reading-search-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "⌘F abre a busca do livro")
        field.typeText("lanterna")
        let count = app.descendants(matching: .any)["reading-search-count"].firstMatch
        let counted = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1 resultado"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 10), .completed, "a contagem do livro: \(count.label)")
        XCTAssertTrue(indicator.label.hasPrefix("Capítulo 1 de 2"), "digitar não muda a leitura de lugar: \(indicator.label)")
        let hit = app.buttons["reading-search-row-0"].firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 5))
        XCTAssertTrue(hit.label.hasPrefix("Capítulo 2 · Capítulo dois: "), hit.label)
        hit.click()
        let atHit = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "Capítulo 2 de 2 · página "), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [atHit], timeout: 10), .completed, "o achado leva ao capítulo dele: \(indicator.label)")
        attachScreenshot(of: app, named: "livro-painel-busca")
    }

    /// A pasta `.epub` que o app Livros guarda: dois capítulos, o primeiro longo o bastante para várias páginas.
    private static func makeBookFolder(named name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).epub", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let paragraph =
            "<p>Uma página de livro lida dentro do mural, em colunas do tamanho da janela, com o papel do tema e o tamanho "
            + "de letra da página. Virar a página leva ao trecho seguinte, sem rolar.</p>"
        let files = [
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
              <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
            </container>
            """,
            "OEBPS/content.opf": """
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
              <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                <dc:identifier id="uid">urn:uuid:leitor-de-teste</dc:identifier>
                <dc:title>Livro do Leitor</dc:title><dc:language>pt-BR</dc:language>
              </metadata>
              <manifest>
                <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
                <item id="c1" href="cap1.xhtml" media-type="application/xhtml+xml"/>
                <item id="c2" href="cap2.xhtml" media-type="application/xhtml+xml"/>
              </manifest>
              <spine><itemref idref="c1"/><itemref idref="c2"/></spine>
            </package>
            """,
            "OEBPS/nav.xhtml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
            <head><title>Sumário</title></head>
            <body><nav epub:type="toc"><ol>
              <li><a href="cap1.xhtml">Capítulo um</a>
                <ol><li><a href="cap1.xhtml">Começo do um</a></li></ol></li>
              <li><a href="cap2.xhtml#dois">Capítulo dois</a></li>
            </ol></nav></body></html>
            """,
            "OEBPS/cap1.xhtml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Um</title></head>
            <body><h1>Capítulo um</h1>\(String(repeating: paragraph, count: 120))</body></html>
            """,
            "OEBPS/cap2.xhtml": """
            <?xml version="1.0" encoding="UTF-8"?>
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Dois</title></head>
            <body><h1 id="dois">Capítulo dois</h1>\(paragraph)<p>Uma lanterna acesa na proa.</p></body></html>
            """,
        ]
        for (path, content) in files {
            let url = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        return folder
    }

    // MARK: Progresso de leitura e menu "Aa" na pílula de zoom

    /// Abre o menu "Aa" da pílula e escolhe a linha de título `title`.
    @MainActor
    private static func chooseComfort(_ title: String, in app: XCUIApplication) {
        let menu = app.descendants(matching: .any)["detail-comfort-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "a pílula tem o menu Aa")
        menu.click()
        let item = app.menuItems[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "o menu Aa tem \"\(title)\"")
        item.click()
    }

    /// Nota: a pílula mostra a porcentagem lida e o menu Aa (fonte e entrelinha, sem papel). A entrelinha ampla deixa a coluna mais
    /// alta que a compacta. As escolhas são preferências reais do app: o fim do teste devolve as do padrão.
    /// Não rodado nesta frente (o Mac estava em uso).
    @MainActor
    func testNotePillShowsProgressAndComfortMenuChangesLineSpacing() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let column = openLongNoteForReading(in: app)
        let progress = app.descendants(matching: .any)["detail-reading-progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 5), "a pílula da nota mostra o progresso")
        XCTAssertTrue(progress.label.hasSuffix("por cento lido"), "rótulo falado: \(progress.label)")

        Self.chooseComfort("Compacta", in: app)
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning else { return }
            Self.chooseComfort("Normal", in: app)
            Self.chooseComfort("Com serifa", in: app)
        }
        let compact = settledFrame(of: column).height
        Self.chooseComfort("Ampla", in: app)
        let loose = settledFrame(of: column).height
        // Folga pequena e fora do ruído de arredondamento: na nota de exemplo a troca de compacta para ampla rende ~15 pt.
        XCTAssertGreaterThan(loose, compact + 8, "entrelinha ampla alonga a coluna: \(compact) → \(loose)")

        // O papel não vale para a nota (o estilo do pacote de texto só leva fontes e espaçamentos).
        app.descendants(matching: .any)["detail-comfort-menu"].firstMatch.click()
        XCTAssertTrue(app.menuItems["Sem serifa"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.menuItems["Sépia"].firstMatch.exists, "a nota não tem a escolha de papel")
        app.typeKey(.escape, modifierFlags: [])
        attachScreenshot(of: app, named: "nota-menu-aa")
    }

    /// A nota de exemplo da leitura: três seções com lista longa (a página rola), um parágrafo dobrado com a palavra "marceneiro" só
    /// na segunda frase, e no fim todos os formatos da barra do editor (marca-texto, negrito, itálico, tachado, código, citação,
    /// linha divisória e tabela).
    private static func noteReadingSample() -> String {
        func list(_ prefix: String) -> String { (1...22).map { "- \(prefix) \($0) da lista" }.joined(separator: "\n") }
        return [
            "# Diário da obra",
            "A visita é na segunda. Medir a parede norte antes do meio-dia.",
            "## Materiais",
            list("Material"),
            "## Prazos",
            "Entrega na sexta. Cobrar o marceneiro sobre a parede do fundo.",
            list("Prazo"),
            "## Fechamento",
            "Texto ==marcado== no fim, com **negrito**, *itálico*, ~~tachado~~ e `código`.",
            "> Citação do cliente.",
            "---",
            "```swift\nlet altura = 2.7\n```",
            "| Item | Valor |\n| --- | --- |\n| Luz | Quente |",
        ].joined(separator: "\n\n")
    }

    /// Cola o texto no campo em foco. Digitar tecla a tecla perde letras quando a página rola e reabre parágrafos a cada tecla.
    @MainActor
    private func paste(_ text: String, in app: XCUIApplication) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        app.typeKey("v", modifierFlags: .command)
    }

    /// Cria uma nota com o texto colado (digitar listas e cercas dispararia as continuações do editor) e a deixa em leitura.
    @MainActor
    private func openNoteForReading(titled title: String, markdown: String, in app: XCUIApplication) {
        app.buttons["Nota"].firstMatch.click()
        app.typeText(title)
        app.typeKey(.return, modifierFlags: [])
        let body = app.textViews["Texto da nota em Markdown"]
        XCTAssertTrue(body.waitForExistence(timeout: 5), "o foco vai para o corpo da nota")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(markdown, forType: .string)
        app.typeKey("v", modifierFlags: .command)
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(app.buttons["Editar"].firstMatch.waitForExistence(timeout: 5), "a nota volta para a leitura")
    }

    /// Painel de leitura da NOTA: o sumário lista os títulos, marca o atual e leva a página até o título; ⌘F acha também no texto
    /// escondido do parágrafo dobrado (e o abre enquanto a busca vale), ⌘G e ⇧⌘G andam pelos achados. A rolagem e o realce só se
    /// conferem pelas capturas anexadas.
    @MainActor
    func testNoteReadingPanelOutlineAndSearch() throws {
        let app = launch(preferences: ["-foldsNoteParagraphs", "YES"])
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        openNoteForReading(titled: "Diário da obra", markdown: Self.noteReadingSample(), in: app)
        let window = app.windows.firstMatch

        // O botão da pílula abre o painel; ele tem o sumário e a busca, sem a aba Destaques.
        let toggle = app.buttons["detail-panel-toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "a pílula da nota tem o botão do painel de leitura")
        XCTAssertEqual(toggle.label, "Mostrar painel de leitura")
        toggle.click()
        XCTAssertTrue(app.descendants(matching: .any)["reading-panel"].firstMatch.waitForExistence(timeout: 5), "o painel abre")
        XCTAssertTrue(app.buttons["reading-panel-tab-search"].firstMatch.exists)
        XCTAssertFalse(app.buttons["reading-panel-tab-highlights"].firstMatch.exists, "destaques são do PDF")

        // Sumário: quatro títulos, o primeiro marcado.
        let titles = ["Diário da obra", "Materiais", "Prazos", "Fechamento"]
        for (index, title) in titles.enumerated() {
            let row = app.buttons["reading-outline-row-\(index)"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5), "o sumário tem a linha \(index)")
            XCTAssertTrue(row.label.hasPrefix(title), "linha \(index): \(row.label)")
        }
        let firstMarked = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Diário da obra, selecionado"),
            object: app.buttons["reading-outline-row-0"].firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [firstMarked], timeout: 5), .completed, "no começo o primeiro título é o atual")

        // Clicar em "Prazos" leva a página até o título e passa a marca.
        // O título da página não tem id; as linhas do painel têm (`reading-...`).
        let prazos = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND NOT (identifier BEGINSWITH %@)", "Prazos", "reading-")).firstMatch
        XCTAssertTrue(prazos.waitForExistence(timeout: 5), "o título está na página")
        XCTAssertGreaterThan(prazos.frame.minY, window.frame.midY, "antes do clique o título está abaixo da dobra")
        app.buttons["reading-outline-row-2"].firstMatch.click()
        let arrived = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in prazos.frame.minY < window.frame.midY && prazos.frame.minY > window.frame.minY },
            object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [arrived], timeout: 5), .completed, "o título veio para a metade de cima: \(prazos.frame)")
        let prazosMarked = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "Prazos, selecionado"),
            object: app.buttons["reading-outline-row-2"].firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [prazosMarked], timeout: 5), .completed, "a marca acompanha o título")
        attachScreenshot(of: app, named: "nota-sumario-prazos")

        // Só o segundo parágrafo foi recolhido pela pessoa antes da busca.
        let delivery = app.buttons["stretch-1"].firstMatch
        XCTAssertTrue(delivery.waitForExistence(timeout: 5))
        XCTAssertTrue(delivery.label.contains("marceneiro"))
        delivery.click()
        XCTAssertEqual(delivery.value as? String, "Só a frase principal")
        app.typeKey("f", modifierFlags: .command)
        let field = app.textFields["reading-search-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "⌘F abre a busca da nota")
        // O foco pedido durante a animação é pedido de novo ~350 ms depois: espera assentar antes de colar.
        Thread.sleep(forTimeInterval: 0.7)
        paste("marceneiro", in: app)
        let count = app.descendants(matching: .any)["reading-search-count"].firstMatch
        let found = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1 de 1"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [found], timeout: 8), .completed, "contador: \(count.label)")
        let row = app.buttons["reading-search-row-0"].firstMatch
        XCTAssertTrue(row.exists, "o achado vira uma linha")
        XCTAssertTrue(row.label.hasPrefix("Prazos: "), "a linha diz a seção: \(row.label)")
        let opened = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'stretch-' AND label CONTAINS 'marceneiro'"))
        XCTAssertTrue(opened.firstMatch.waitForExistence(timeout: 5), "a busca abre o parágrafo dobrado que guarda o achado")
        Thread.sleep(forTimeInterval: 0.5)
        attachScreenshot(of: app, named: "nota-busca-realce")

        // Esc limpa o campo: o parágrafo volta dobrado.
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(opened.firstMatch.waitForNonExistence(timeout: 5), "sem busca o parágrafo volta à frase curta")

        // ⌘G e ⇧⌘G andam pelos dois achados de "parede" (um deles também em parágrafo dobrado).
        field.click()
        paste("parede", in: app)
        let first = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1 de 2"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [first], timeout: 8), .completed, "contador: \(count.label)")
        app.typeKey("g", modifierFlags: .command)
        let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "2 de 2"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 5), .completed, "⌘G vai ao segundo: \(count.label)")
        app.typeKey("g", modifierFlags: [.command, .shift])
        let back = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "1 de 2"), object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [back], timeout: 5), .completed, "⇧⌘G volta ao primeiro: \(count.label)")

        // O painel fecha com ⌃⌘I e leva a busca junto.
        app.typeKey("i", modifierFlags: [.command, .control])
        XCTAssertTrue(app.descendants(matching: .any)["reading-panel"].firstMatch.waitForNonExistence(timeout: 5), "⌃⌘I oculta o painel")
    }

    /// A nota curta com todos os formatos da barra do editor: na página de leitura nenhuma marcação aparece crua (`==`, `**`, `~~`,
    /// crases), e a página e o cartão no mural vão anexados para a conferência visual (títulos, listas, citação, código, divisória,
    /// marca-texto e tabela).
    @MainActor
    func testNoteFormatsOnPageAndCard() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        openNoteForReading(titled: "Formatos", markdown: Self.noteFormatsSample(), in: app)
        // O texto de um `StaticText` chega como valor, não como rótulo.
        let title = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", "Texto com marca", "Texto com marca"))
            .firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "o parágrafo aparece sem a marcação de linha")
        for raw in ["==", "**", "~~", "`"] {
            let leaked = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", raw, raw))
            XCTAssertEqual(leaked.count, 0, "\(raw) cru na página: \(leaked.firstMatch.debugDescription)")
        }
        Thread.sleep(forTimeInterval: 0.8)
        attachScreenshot(of: app, named: "nota-formatos-na-pagina")

        app.buttons["Voltar"].firstMatch.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "volta ao mural")
        Thread.sleep(forTimeInterval: 0.8)
        attachScreenshot(of: app, named: "nota-formatos-no-cartao")
    }

    /// Uma nota curta (cabe inteira no cartão) com os formatos da barra: títulos 1 a 3, marca-texto, negrito, itálico, tachado, código
    /// em linha, link, listas, tarefa, citação, divisória, bloco de código e tabela.
    private static func noteFormatsSample() -> String {
        [
            "# Título um",
            "## Título dois",
            "Texto com ==marca==, **negrito**, *itálico*, ~~tachado~~, `código` e [link](https://example.com).",
            "- item da lista\n- [ ] tarefa a fazer",
            "> Citação do cliente.",
            "---",
            "```swift\nlet altura = 2.7\n```",
            "| Item | Valor |\n| --- | --- |\n| Luz | Quente |",
        ].joined(separator: "\n\n")
    }

    /// Livro: o capítulo e a página estão na pílula (id `book-page-indicator`, como no antigo rodapé) e o menu Aa tem o papel.
    /// Não rodado nesta frente. A cor do papel só se confere pela captura anexada.
    @MainActor
    func testBookPillShowsChapterAndPageAndPaperMenu() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let url = try Self.makeBookFolder(named: "leitor-livro-aa")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([url as NSURL])
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["Livro, Livro do Leitor"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "⌘V com a pasta .epub deveria criar um cartão de livro")
        card.click()

        let indicator = app.descendants(matching: .any)["book-page-indicator"].firstMatch
        let opened = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label BEGINSWITH %@", "Capítulo 1 de 2 · página 1 de "), object: indicator)
        XCTAssertEqual(XCTWaiter.wait(for: [opened], timeout: 10), .completed, "o livro abre no começo: \(indicator.label)")
        XCTAssertTrue(
            app.descendants(matching: .any)["detail-zoom-pill"].firstMatch.descendants(matching: .any)["book-page-indicator"].exists,
            "o indicador mora na pílula de zoom")

        Self.chooseComfort("Escuro", in: app)
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning else { return }
            Self.chooseComfort("Tema", in: app)
        }
        XCTAssertTrue(indicator.exists, "trocar o papel não tira o indicador")
        attachScreenshot(of: app, named: "livro-papel-escuro")
        Self.chooseComfort("Sépia", in: app)
        attachScreenshot(of: app, named: "livro-papel-sepia")
    }

    /// PDF: a pílula mostra "Página 1 de 3", acompanha a página e não tem o menu Aa.
    /// Não rodado nesta frente.
    @MainActor
    func testPDFPillShowsPageProgressWithoutComfortMenu() throws {
        let app = launch()
        // `openReadingPDF` já cola o PDF e abre a página dele.
        try openReadingPDF(in: app)
        let progress = app.descendants(matching: .any)["detail-reading-progress"].firstMatch
        let first = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Página 1 de 3"), object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [first], timeout: 10), .completed, "abre na primeira página: \(progress.label)")
        XCTAssertFalse(app.descendants(matching: .any)["detail-comfort-menu"].firstMatch.exists, "o PDF não tem o menu Aa")

        app.buttons["detail-panel-toggle"].firstMatch.click()
        let thirdChapter = app.buttons["reading-outline-row-2"].firstMatch
        XCTAssertTrue(thirdChapter.waitForExistence(timeout: 5))
        thirdChapter.click()
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", "Página 1 de 3"), object: progress)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 8), .completed, "o sumário leva à página 3: \(progress.label)")
        attachScreenshot(of: app, named: "pdf-progresso")
    }

    /// PDF de três páginas com texto de verdade e sumário de três itens (páginas 1, 2 e 3).
    private static func makeReadingPDF(named name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        let pages = [
            "Primeira página sobre o mural do Buvard: um quadro para guardar ideias.",
            "Segunda página com outra menção ao mural, em minúsculas.",
            "Terceira página, sem nenhuma das palavras buscadas.",
        ]
        for text in pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            (text as NSString).draw(
                in: CGRect(x: 72, y: 72, width: 468, height: 648), withAttributes: [.font: NSFont.systemFont(ofSize: 18)])
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        let titles = ["Primeira", "Segunda", "Terceira"]
        let children: [[CFString: Any]] = titles.enumerated().map { index, title in
            [kCGPDFOutlineTitle: title, kCGPDFOutlineDestination: index + 1]
        }
        CGPDFContextSetOutline(context, [kCGPDFOutlineChildren: children] as CFDictionary)
        context.closePDF()
        return url
    }
}
