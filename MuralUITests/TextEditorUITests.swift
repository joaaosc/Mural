import AppKit
import XCTest

/// A janela do editor de texto aberta de verdade: abrir pelo menu, digitar, formatar pelo atalho e fechar com a confirmação.
final class TextEditorUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O editor dentro do Buvard: com a opção dos Ajustes desligada, o menu abre a janela do próprio app.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-editorAsSeparateApp", "NO", "-uiTesting"]
        app.launch()
        app.activate()
        return app
    }

    /// Abre o editor pelo item "Abrir Editor de Texto" do menu Visualizar.
    @MainActor
    private func openEditorFromMenu(in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems
            .containing(.menuItem, identifier: "Abrir Editor de Texto")
            .firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o comando do editor deveria estar em um menu da barra")
        let menuIsHittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [menuIsHittable], timeout: 5), .completed)
        menu.click()
        app.menuItems["Abrir Editor de Texto"].click()
    }

    @MainActor
    private func editorWindow(in app: XCUIApplication) -> XCUIElement {
        app.windows["Editor de texto"].firstMatch
    }

    /// O texto do campo, por valor de acessibilidade.
    @MainActor
    private func fieldText(in app: XCUIApplication) -> String {
        editorWindow(in: app).textViews.firstMatch.value as? String ?? ""
    }

    @MainActor
    func testTypeFormatCloseWithConfirmationAndReopenEmpty() throws {
        let app = launch()
        openEditorFromMenu(in: app)
        let window = editorWindow(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor deveria abrir")

        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("ovos\nleite")

        // A contagem de palavras fica no canto de baixo à direita da janela.
        let wordCount = window.descendants(matching: .any)["text-editor-word-count"].firstMatch
        XCTAssertTrue(wordCount.waitForExistence(timeout: 5), "a contagem de palavras deveria aparecer")
        XCTAssertLessThan(window.frame.maxX - wordCount.frame.maxX, 40, "encostada à direita")
        XCTAssertLessThan(window.frame.maxY - wordCount.frame.maxY, 40, "encostada embaixo")

        // ⌘⇧L: lista com marcadores. O primeiro ⌘A também confirma a correção automática da última palavra ("leite" vira
        // "Leite"), que deixa só o cursor; o segundo seleciona o texto todo. Sem seleção, a lista vale só para a linha do cursor.
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("l", modifierFlags: [.command, .shift])
        let isList = NSPredicate { _, _ in self.fieldText(in: app).hasPrefix("- ") }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: isList, object: nil)], timeout: 5), .completed)
        XCTAssertEqual(fieldText(in: app).lowercased(), "- ovos\n- leite")
        let listText = fieldText(in: app)

        // Fechar com texto pergunta; "Cancelar" mantém o texto.
        window.buttons[XCUIIdentifierCloseWindow].click()
        let discardButton = app.buttons["Descartar"].firstMatch
        XCTAssertTrue(discardButton.waitForExistence(timeout: 5), "fechar com texto deveria pedir confirmação")
        // O botão de cancelar é do sistema (o rótulo segue o idioma do Mac): Esc cancela.
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(discardButton.waitForNonExistence(timeout: 5), "a pergunta some")
        XCTAssertTrue(window.exists, "Cancelar mantém a janela")
        XCTAssertEqual(fieldText(in: app), listText)

        // "Descartar" fecha a janela.
        window.buttons[XCUIIdentifierCloseWindow].click()
        let discard = app.buttons["Descartar"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.click()
        XCTAssertTrue(window.waitForNonExistence(timeout: 5), "Descartar fecha a janela")

        // Reaberto, o editor está vazio e fecha direto, sem pergunta.
        openEditorFromMenu(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertEqual(fieldText(in: app), "")
        window.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(window.waitForNonExistence(timeout: 5), "vazio fecha sem confirmação")
        XCTAssertFalse(app.buttons["Descartar"].exists)
    }

    // MARK: Barra de formatação

    /// Espera o texto do campo ficar igual ao esperado, sem diferença de maiúsculas (a correção automática do Mac pode pôr
    /// maiúscula no começo da linha).
    @MainActor
    private func waitForText(_ expected: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let matches = NSPredicate { _, _ in self.fieldText(in: app).lowercased() == expected.lowercased() }
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: matches, object: nil)], timeout: 5)
        XCTAssertEqual(result, .completed, "texto do campo: \(fieldText(in: app))", file: file, line: line)
    }

    /// A barra do alto formata o Markdown: negrito e bloco de código pelos botões, a letra pelo menu "Aa"; com texto longo, as
    /// primeiras linhas rolam por baixo da barra. A janela vai anexada no claro e no escuro.
    @MainActor
    func testToolbarFormatsBoldAndCodeBlockAndChangesTheFont() throws {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.terminate()
            app.launchArguments = [
                "-ApplePersistenceIgnoreState", "YES", "-editorAsSeparateApp", "NO", "-appAppearance", appearance, "-uiTesting",
            ]
            app.launch()
            app.activate()
            openEditorFromMenu(in: app)
            let window = editorWindow(in: app)
            XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor deveria abrir")
            let field = window.textViews.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.click()
            field.typeText("Compras")
            app.typeKey("a", modifierFlags: .command)

            // Negrito pelo botão da barra.
            let bold = window.descendants(matching: .any)["editor-toolbar-bold"].firstMatch
            XCTAssertTrue(bold.waitForExistence(timeout: 5), "a barra deveria ter o negrito")
            bold.click()
            waitForText("**Compras**", in: app)
            let state = XCTAttachment(string: "negrito: valor \(String(describing: bold.value)), selecionado \(bold.isSelected)")
            state.name = "estado-do-negrito-\(appearance)"
            state.lifetime = .keepAlways
            add(state)
            let boldOn = XCTAttachment(screenshot: window.screenshot())
            boldOn.name = "negrito-aceso-\(appearance)"
            boldOn.lifetime = .keepAlways
            add(boldOn)

            // Uma ação, um ⌘Z: desfazer tira só o negrito (não o que foi digitado antes), e refazer o devolve.
            app.typeKey("z", modifierFlags: .command)
            waitForText("Compras", in: app)
            app.typeKey("z", modifierFlags: [.command, .shift])
            waitForText("**Compras**", in: app)

            // Bloco de código pelo botão, numa linha nova: as cercas envolvem a linha do cursor.
            app.typeKey(.rightArrow, modifierFlags: .command)
            field.typeText("\nx = 1")
            let codeBlock = window.descendants(matching: .any)["editor-toolbar-codeblock"].firstMatch
            XCTAssertTrue(codeBlock.waitForExistence(timeout: 5), "a barra deveria ter o bloco de código")
            codeBlock.click()
            let formatted = "**Compras**\n```\nx = 1\n```"
            waitForText(formatted, in: app)

            // A letra pelo menu "Aa": Mono. O texto não muda.
            window.descendants(matching: .any)["editor-toolbar-font"].firstMatch.click()
            let mono = app.menuItems["Mono"].firstMatch
            XCTAssertTrue(mono.waitForExistence(timeout: 5), "o menu da fonte deveria oferecer Mono")
            mono.click()
            XCTAssertEqual(fieldText(in: app).lowercased(), formatted.lowercased(), "trocar a fonte não muda o texto")

            // Enter num item de lista continua a lista, com o marcador do item seguinte.
            app.typeKey(.downArrow, modifierFlags: .command)
            field.typeText("\n- leite\n")
            waitForText(formatted + "\n- leite\n- ", in: app)

            // Texto longo depois do bloco: o campo rola até o fim e as primeiras linhas passam por baixo da barra.
            app.typeKey(.downArrow, modifierFlags: .command)
            field.typeText("\n")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(
                (1...40).map { "Linha \($0) do texto que rola por baixo da barra de ferramentas do editor." }.joined(separator: "\n"),
                forType: .string)
            app.typeKey("v", modifierFlags: .command)
            XCTAssertTrue(fieldText(in: app).hasSuffix("Linha 40 do texto que rola por baixo da barra de ferramentas do editor."))
            Thread.sleep(forTimeInterval: 0.5)
            let screenshot = XCTAttachment(screenshot: window.screenshot())
            screenshot.name = "barra-com-texto-por-baixo-\(appearance)"
            screenshot.lifetime = .keepAlways
            add(screenshot)

            window.buttons[XCUIIdentifierCloseWindow].click()
            let discard = app.buttons["Descartar"].firstMatch
            if discard.waitForExistence(timeout: 5) { discard.click() }
            XCTAssertTrue(window.waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    // MARK: Inserir

    /// Abre o botão Inserir e escolhe o item.
    @MainActor
    private func chooseInsertion(_ id: String, in app: XCUIApplication, window: XCUIElement) {
        window.descendants(matching: .any)["text-editor-insert"].firstMatch.click()
        let item = app.menuItems["text-editor-insert-\(id)"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "o menu Inserir deveria ter \(id)")
        item.click()
    }

    @MainActor
    func testInsertButtonOffersEachKindAndInsertsLinkAndMusic() throws {
        let app = launch()
        openEditorFromMenu(in: app)
        let window = editorWindow(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor deveria abrir")
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()

        // Todos os itens, com o Finder no fim.
        let button = window.descendants(matching: .any)["text-editor-insert"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "a barra deveria ter o botão Inserir")
        button.click()
        for id in ["photos", "music", "reminder", "link", "contact", "finder"] {
            XCTAssertTrue(app.menuItems["text-editor-insert-\(id)"].firstMatch.waitForExistence(timeout: 5), "falta \(id)")
        }
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "menu-inserir"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.typeKey(.escape, modifierFlags: [])

        // Link: o endereço vira um cartão no texto.
        chooseInsertion("link", in: app, window: window)
        let address = app.descendants(matching: .any)["link-insert-field"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5), "a folha do link deveria abrir")
        let confirm = app.descendants(matching: .any)["link-insert-confirm"].firstMatch
        XCTAssertFalse(confirm.isEnabled, "sem endereço, Inserir fica desligado")
        address.typeText("https://www.apple.com/br/mac\n")
        XCTAssertTrue(address.waitForNonExistence(timeout: 5), "inserir fecha a folha")
        XCTAssertEqual(fieldText(in: app).filter { $0 == "\u{FFFC}" }.count, 1, "o link deveria virar um cartão")

        // Música: a busca acha o item do catálogo falso, e Return o põe no texto.
        chooseInsertion("music", in: app, window: window)
        let search = app.descendants(matching: .any)["music-search-field"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5), "a folha de música deveria abrir")
        search.typeText("Invent")
        let insertMusic = app.descendants(matching: .any)["music-search-insert"].firstMatch
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: insertMusic)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed, "o primeiro resultado já vem escolhido")
        let sheet = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        sheet.name = "busca-musica"
        sheet.lifetime = .keepAlways
        add(sheet)
        insertMusic.click()
        XCTAssertTrue(search.waitForNonExistence(timeout: 5), "inserir fecha a folha")
        XCTAssertEqual(fieldText(in: app).filter { $0 == "\u{FFFC}" }.count, 2, "a música deveria virar outro cartão")

        // Fechada a folha, o editor continua na frente, e os dois cartões aparecem como tiras.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(field.isHittable, "o editor deveria continuar na frente da janela do mural")
        let cards = XCTAttachment(screenshot: field.screenshot())
        cards.name = "tiras-no-editor"
        cards.lifetime = .keepAlways
        add(cards)

        window.buttons[XCUIIdentifierCloseWindow].click()
        let discard = app.buttons["Descartar"].firstMatch
        if discard.waitForExistence(timeout: 5) { discard.click() }
        XCTAssertTrue(window.waitForNonExistence(timeout: 5))
    }

    // MARK: Anexos

    /// Põe na área de transferência uma imagem azul, que não se confunde com nada do editor.
    private func copyBlueImage() throws {
        let image = NSImage(size: NSSize(width: 64, height: 48), flipped: false) { rect in
            NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let png = try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
    }

    /// Quantos pontos azuis, numa grade de 6 pixels, há na captura do campo.
    @MainActor
    private func bluePoints(in field: XCUIElement) throws -> Int {
        let tiff = try XCTUnwrap(field.screenshot().image.tiffRepresentation)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        var count = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 6) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 6) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.blueComponent > 0.8, color.redComponent < 0.25, color.greenComponent < 0.35 { count += 1 }
            }
        }
        return count
    }

    /// O vídeo do defeito: colada no fim, a imagem ficava em branco até se digitar depois dela, e ao voltar com o cursor sumia de
    /// novo, com o texto de baixo saltando uma linha.
    @MainActor
    func testPastedImageStaysVisibleWhileTheCursorMoves() throws {
        let app = launch()
        openEditorFromMenu(in: app)
        let window = editorWindow(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor deveria abrir")
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("eeee")
        try copyBlueImage()
        app.typeKey("v", modifierFlags: .command)

        Thread.sleep(forTimeInterval: 0.3)
        let screenshot = XCTAttachment(screenshot: field.screenshot())
        screenshot.name = "imagem-colada"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let wholeImage = try bluePoints(in: field)
        XCTAssertGreaterThan(wholeImage, 100, "a imagem deveria aparecer logo depois de colar")

        // Sem nada digitado: o cursor sobe, desce e volta, e a imagem fica igual em cada passo.
        for (key, moment) in [
            (XCUIKeyboardKey.upArrow, "cursor acima"), (.downArrow, "cursor abaixo"), (.leftArrow, "cursor à esquerda"),
            (.rightArrow, "cursor à direita"),
        ] {
            app.typeKey(key, modifierFlags: [])
            Thread.sleep(forTimeInterval: 0.15)
            XCTAssertEqual(try bluePoints(in: field), wholeImage, "\(moment): a imagem deveria continuar inteira")
        }

        // Escrever continua na linha de baixo, com a imagem à vista. Números: a correção automática do campo não mexe neles.
        field.typeText("123")
        XCTAssertEqual(try bluePoints(in: field), wholeImage, "digitar não mexe na imagem")
        let text = fieldText(in: app)
        XCTAssertTrue(text.hasSuffix("\n123"), "o texto fica na linha de baixo da imagem: \(text)")

        // ⌫ até o começo da linha e mais um apaga a imagem; ⌘Z a devolve.
        for _ in 0..<4 { app.typeKey(.delete, modifierFlags: []) }
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(try bluePoints(in: field), 0, "⌫ apaga a imagem")
        app.typeKey("z", modifierFlags: .command)
        Thread.sleep(forTimeInterval: 0.3)
        XCTAssertEqual(try bluePoints(in: field), wholeImage, "⌘Z devolve a imagem")
    }

    /// O controle "Markdown | Formatado" do canto da janela (a barra não tem lugar para ele): "Formatado" mostra o `#` como título, sem o marcador, e o texto do campo fica como
    /// estava ao voltar para "Markdown", com o foco do teclado de volta no campo.
    @MainActor
    func testModeControlShowsFormattedPreviewAndKeepsTheText() throws {
        let app = launch()
        openEditorFromMenu(in: app)
        let window = editorWindow(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor deveria abrir")
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("# Plano de viagem")

        let formatted = window.radioButtons.matching(NSPredicate(format: "label == %@", "Formatado")).firstMatch
        XCTAssertTrue(formatted.waitForExistence(timeout: 5), "a janela deveria ter o controle Markdown | Formatado")
        formatted.click()
        let heading = window.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR value == %@", "Plano de viagem", "Plano de viagem")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "o # vira texto de título, sem o marcador")
        XCTAssertFalse(field.isHittable, "a prévia fica por cima: o clique não chega ao campo do Markdown")
        // O campo escondido não recebe teclas: digitar na prévia não muda o texto nem tira a prévia da tela.
        app.typeText("zzz")
        XCTAssertTrue(heading.exists, "digitar na prévia não volta ao Markdown")

        window.radioButtons.matching(NSPredicate(format: "label == %@", "Markdown")).firstMatch.click()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable, "o campo volta a receber o clique")
        XCTAssertEqual(fieldText(in: app), "# Plano de viagem", "o texto não muda com a troca nem com o que se digitou na prévia")
        let focus = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in Self.isKeyboardFocused(field.debugDescription) }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [focus], timeout: 5), .completed, "o foco do teclado volta ao campo")
    }

    /// No modo Formatado o campo não aceita edição: o seletor de estilo, as ênfases, o link, Inserir e "Transformar texto" da barra
    /// (e o Inserir do menu Editar) desligam, como o menu Formatar; a fonte e "Colar no mural…" seguem ativos, e tudo volta ao mudar
    /// para Markdown.
    @MainActor
    func testFormattedModeDisablesEditingControls() throws {
        let app = launch()
        openEditorFromMenu(in: app)
        let window = editorWindow(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor deveria abrir")
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Oi")

        func control(_ id: String) -> XCUIElement { window.descendants(matching: .any)[id].firstMatch }
        // Numa janela estreita os itens de baixa prioridade (Inserir, Transformar texto) vão para o "»" e saem da árvore da barra:
        // `inToolbarOnly` só confere o que está à vista; o menu Editar, sempre presente, cobre o resto.
        func waitEnabled(_ id: String, _ expected: Bool, _ message: String, inToolbarOnly: Bool = false) {
            let element = control(id)
            if inToolbarOnly, !element.exists { return }
            let enabled = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in element.exists && element.isEnabled == expected }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed, message)
        }
        func mode(_ label: String) -> XCUIElement {
            window.radioButtons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        }

        mode("Formatado").click()
        waitEnabled("editor-toolbar-paragraph", false, "o seletor de estilo desliga no modo Formatado")
        for style in ["bold", "italic"] {
            waitEnabled("editor-toolbar-\(style)", false, "a ênfase \(style) desliga no modo Formatado")
        }
        waitEnabled("editor-toolbar-link", false, "o link desliga no modo Formatado")
        waitEnabled("text-editor-insert", false, "Inserir desliga no modo Formatado", inToolbarOnly: true)
        waitEnabled("text-editor-more-formats", false, "Transformar texto desliga no modo Formatado", inToolbarOnly: true)
        waitEnabled("editor-toolbar-font", true, "a fonte segue ativa")
        waitEnabled("text-editor-paste", true, "Colar no mural segue ativo")

        // O menu Editar: o submenu Inserir também desliga.
        let editMenu = app.menuBars.menuBarItems["Editar"]
        editMenu.click()
        let insertItem = app.menuItems["Inserir"].firstMatch
        XCTAssertTrue(insertItem.waitForExistence(timeout: 5), "o menu Editar deveria ter Inserir")
        XCTAssertFalse(insertItem.isEnabled, "Inserir do menu Editar desliga no modo Formatado")
        app.typeKey(.escape, modifierFlags: [])

        mode("Markdown").click()
        waitEnabled("editor-toolbar-link", true, "o link volta no modo Markdown")
        waitEnabled("editor-toolbar-paragraph", true, "o seletor de estilo volta no modo Markdown")
    }

    /// "Mostrar formatado" (⌃⌘P) no menu Formatar alterna o modo: a marca do menu não chega ao teste, então a prova é o efeito, o botão
    /// do link desligado no modo Formatado.
    @MainActor
    func testShowFormattedTogglesTheModeFromTheMenu() throws {
        let app = launch()
        openEditorFromMenu(in: app)
        let window = editorWindow(in: app)
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor deveria abrir")
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Oi **negrito**")
        let link = window.descendants(matching: .any)["editor-toolbar-link"].firstMatch
        func waitLinkEnabled(_ expected: Bool, _ message: String) {
            let enabled = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in link.exists && link.isEnabled == expected }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed, message)
        }
        waitLinkEnabled(true, "no modo Markdown o link está ativo")

        app.typeKey("p", modifierFlags: [.control, .command])
        waitLinkEnabled(false, "⌃⌘P mostra o texto formatado e desliga o link")
        app.typeKey("p", modifierFlags: [.control, .command])
        waitLinkEnabled(true, "⌃⌘P de novo volta ao Markdown")

        // O mesmo pelo menu Formatar.
        app.menuBars.menuBarItems["Formatar"].click()
        app.menuItems["Mostrar formatado"].firstMatch.click()
        waitLinkEnabled(false, "o item do menu Formatar mostra o texto formatado")
        app.menuBars.menuBarItems["Formatar"].click()
        app.menuItems["Mostrar formatado"].firstMatch.click()
        waitLinkEnabled(true, "o item do menu Formatar volta ao Markdown")
    }

    /// O foco do teclado não é propriedade pública do elemento no macOS: só aparece na linha "Attributes:" da descrição de
    /// depuração dele (as linhas seguintes citam os ancestrais, que também podem estar marcados).
    nonisolated private static func isKeyboardFocused(_ debugDescription: String) -> Bool {
        debugDescription.split(separator: "\n").first { $0.hasPrefix("Attributes:") }?.contains("Keyboard Focused") ?? false
    }
}
