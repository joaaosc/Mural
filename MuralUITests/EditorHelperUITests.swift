import AppKit
import XCTest

/// O editor de texto como app separado (o padrão dos Ajustes): Janela › "Abrir Editor de Texto" abre o Editor do Buvard, que aparece
/// como app próprio (Dock, ⌘-Tab, menus, janela) com o editor completo, guarda o texto sozinho, fecha junto com o Buvard (o texto volta
/// na abertura seguinte) e manda o texto de volta ao Buvard por "Colar no Mural…".
///
/// O auxiliar é achado pelo caminho, dentro do Buvard em teste (`XCUIApplication(url:)`): pelo identificador, o XCTest pode achar
/// outra cópia construída. O texto do SwiftUI chega à acessibilidade como valor.
final class EditorHelperUITests: XCTestCase {
    private let helperIdentifier = "com.joaocosta.Mural.Editor"
    private let helperName = "Editor do Buvard"
    private let menuItemTitle = "Abrir Editor de Texto"

    override func setUpWithError() throws {
        // Cada verificação é uma evidência independente: uma falha não esconde as seguintes.
        continueAfterFailure = true
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting". A opção dos Ajustes fica ligada, qualquer que seja o valor guardado.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-editorAsSeparateApp", "YES", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        return app
    }

    /// O auxiliar de dentro do Buvard em teste, fechado antes de começar.
    @MainActor
    private func helper() throws -> XCUIApplication {
        // O caminho do auxiliar vem do Buvard em teste aberto. Rodado sozinho, sem um teste antes que o deixou aberto, o Buvard é
        // aberto aqui só para isso e fechado de novo (`XCUIApplication` não diz onde está o app; procurar pelo identificador
        // acharia a cópia instalada).
        func running() -> URL? {
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural").first?.bundleURL
        }
        let opened = running() == nil ? launch() : nil
        let muralURL = try XCTUnwrap(running())
        opened?.terminate()
        let editor = XCUIApplication(url: muralURL.appending(path: "Contents/Helpers/\(helperName).app"))
        editor.terminate()
        return editor
    }

    /// Abre o editor pelo menu Janela, como o painel da barra de menus faz.
    @MainActor
    private func openEditorFromMenu(in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: menuItemTitle).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o item deveria estar em um menu da barra")
        let menuIsHittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [menuIsHittable], timeout: 5), .completed)
        menu.click()
        app.menuItems[menuItemTitle].click()
    }

    /// Abre o auxiliar sozinho, com o Buvard fechado, com os mesmos argumentos de teste que o Buvard lhe passa ao abri-lo (o auxiliar os
    /// repassa ao Buvard que abrir por "Colar no Mural…").
    @MainActor
    private func launchAlone(_ editor: XCUIApplication) {
        editor.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-editorAsSeparateApp", "YES", "-uiTesting"]
        editor.launchInPortuguese()
        editor.activate()
    }

    /// Os testes usam o mesmo contêiner do Editor do Buvard de verdade: o Buvard, em sandbox, não consegue passar `-uiTesting` ao
    /// auxiliar (`NSWorkspace.OpenConfiguration.arguments` é ignorado para quem roda em sandbox), e esvaziar o campo apaga o rascunho
    /// guardado. Se o auxiliar abriu com texto, o rascunho pode ser da pessoa: o teste para sem tocar em nada.
    @MainActor
    private func skipIfTheHelperKeepsADraft(_ field: XCUIElement) throws {
        let hasText = NSPredicate { _, _ in !((field.value as? String) ?? "").isEmpty }
        guard XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: hasText, object: nil)], timeout: 2) == .completed else { return }
        throw XCTSkip("o Editor do Buvard abriu com um rascunho guardado, talvez da pessoa: esvazie-o à mão antes destes testes")
    }

    /// Escreve no campo do auxiliar: o texto guardado da vez anterior volta ao abrir, então limpa o campo antes de digitar. A
    /// digitação simulada às vezes perde uma tecla com o Mac ocupado: confere o campo e escreve de novo, uma vez, se faltou alguma.
    @MainActor
    private func write(_ text: String, in editor: XCUIApplication, field: XCUIElement) {
        for _ in 0..<2 {
            field.click()
            editor.typeKey("a", modifierFlags: .command)
            editor.typeKey(.delete, modifierFlags: [])
            field.typeText(text)
            if fieldShows(text, field) { return }
        }
        XCTFail("o campo deveria mostrar o texto digitado: \(field.value as? String ?? "sem valor")")
    }

    /// O campo mostra o texto; o rascunho guardado volta um instante depois de a janela abrir.
    @MainActor
    private func fieldShows(_ text: String, _ field: XCUIElement) -> Bool {
        let shown = NSPredicate(format: "value == %@", text)
        return XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: shown, object: field)], timeout: 10) == .completed
    }

    /// Esvazia o campo do auxiliar e sai por ⌘Q: com o campo vazio, o rascunho guardado é apagado e a próxima abertura é em branco.
    @MainActor
    private func closeEmpty(_ editor: XCUIApplication, field: XCUIElement) {
        guard editor.state != .notRunning else { return }
        editor.activate()
        field.click()
        editor.typeKey("a", modifierFlags: .command)
        editor.typeKey(.delete, modifierFlags: [])
        editor.typeKey("q", modifierFlags: .command)
        if !editor.wait(for: .notRunning, timeout: 10) { editor.terminate() }
    }

    @MainActor
    private func attachScreen(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func attachText(_ text: String, _ name: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testHelperOpensAsItsOwnAppWithTheFullEditor() throws {
        let mural = launch()
        let editor = try helper()

        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).first
        let launched = HelperLocalization.forHelper(at: running?.bundleURL, running: running)
        let window = editor.windows[launched.appName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do auxiliar deveria abrir")

        // App próprio: política normal (Dock e ⌘-Tab), nome próprio e pacote dentro do Buvard.
        XCTAssertEqual(running?.activationPolicy, .regular)
        XCTAssertEqual(running?.localizedName, launched.appName)
        XCTAssertTrue(
            running?.bundleURL?.path.hasSuffix("Buvard.app/Contents/Helpers/\(helperName).app") == true,
            "o auxiliar deveria rodar de dentro do Buvard: \(running?.bundleURL?.path ?? "sem caminho")")

        // O Dock mostra um item com o nome do auxiliar, ao lado do Buvard.
        let dock = XCUIApplication(bundleIdentifier: "com.apple.dock")
        let dockItems = dock.descendants(matching: .any)
        let helperInDock = dockItems.matching(NSPredicate(format: "label == %@ OR title == %@", launched.appName, launched.appName))
        XCTAssertTrue(helperInDock.firstMatch.waitForExistence(timeout: 5), "o Dock deveria ter o item do auxiliar")

        // Menus próprios do auxiliar: o do app com o nome dele, e Formatar com o negrito e o itálico do editor.
        let menuTitles = editor.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title)
        attachText(menuTitles.joined(separator: "\n"), "Menus do auxiliar")
        XCTAssertTrue(menuTitles.contains(launched.appName), "o menu do app deveria ter o nome do auxiliar: \(menuTitles)")
        XCTAssertTrue(menuTitles.contains(launched.formatMenu), "o auxiliar deveria ter o menu Formatar: \(menuTitles)")

        // O editor completo: o campo, a contagem de palavras e a barra com "Colar no Mural…".
        XCTAssertTrue(window.descendants(matching: .any)["text-editor-window"].firstMatch.waitForExistence(timeout: 5))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "o campo de texto do editor")
        try skipIfTheHelperKeepsADraft(field)
        write("Visita à obra", in: editor, field: field)
        let count = window.descendants(matching: .any)["text-editor-word-count"].firstMatch
        let threeWords = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", launched.threeWords, launched.threeWords)
        let counted = XCTNSPredicateExpectation(predicate: threeWords, object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 5), .completed, "a contagem acompanha o texto")
        XCTAssertTrue(window.buttons[launched.pasteButton].firstMatch.exists, "o botão Colar no Mural… está na barra")
        attachScreen("Editor do Buvard com o editor completo")

        // Abrir de novo pelo Buvard traz o mesmo auxiliar para a frente, com o texto: nunca uma segunda cópia.
        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 10), "o auxiliar já aberto volta para a frente")
        XCTAssertEqual(NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).count, 1)
        XCTAssertEqual(field.value as? String, "Visita à obra", "com o texto que tinha")

        closeEmpty(editor, field: field)
    }

    /// O auxiliar guarda o texto sozinho e fecha junto com o Buvard (regra 2.4.5(iii) da App Store), sem perguntar nada; aberto de novo,
    /// o texto volta. Esvaziar o campo apaga o rascunho: a abertura seguinte é em branco.
    @MainActor
    func testHelperQuitsWithTheMuralAndTheTextComesBackNextTime() throws {
        let mural = launch()
        let editor = try helper()

        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).first
        let launched = HelperLocalization.forHelper(at: running?.bundleURL, running: running)
        let launchedWindow = editor.windows[launched.appName].firstMatch
        XCTAssertTrue(launchedWindow.waitForExistence(timeout: 10))
        let field = launchedWindow.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try skipIfTheHelperKeepsADraft(field)
        // Sem "c" minúsculo: a digitação simulada deste Mac perde essa letra nos campos de texto (visto também na busca e na legenda
        // do Buvard, 04/11), e o teste é da gravação, não da digitação.
        write("Ligar para a Bia às 15h", in: editor, field: field)

        // ⌘Q no Mural: o auxiliar guarda o texto e sai junto, sem perguntar nada.
        mural.activate()
        mural.typeKey("q", modifierFlags: .command)
        if !mural.wait(for: .notRunning, timeout: 15) {
            attachScreen("Mural não saiu pelo ⌘Q")
            mural.terminate()
        }
        XCTAssertEqual(mural.state, .notRunning)
        XCTAssertTrue(editor.wait(for: .notRunning, timeout: 15), "o auxiliar deveria sair junto com o Buvard")

        // Aberto de novo, sozinho (o Buvard continua fechado): o texto da vez anterior voltou.
        launchAlone(editor)
        let window = editor.windows[helperName].firstMatch
        let reopenedField = window.textViews.firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do auxiliar abre de novo")
        XCTAssertTrue(
            fieldShows("Ligar para a Bia às 15h", reopenedField), "o texto voltou: \(reopenedField.value as? String ?? "sem valor")")
        attachScreen("Auxiliar com o texto de volta")

        // Sem texto, nada fica guardado: a abertura seguinte é em branco.
        closeEmpty(editor, field: reopenedField)
        XCTAssertTrue(editor.wait(for: .notRunning, timeout: 10), "o auxiliar sai por ⌘Q, sem perguntar")
        launchAlone(editor)
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        XCTAssertTrue(reopenedField.waitForExistence(timeout: 5))
        XCTAssertEqual((reopenedField.value as? String) ?? "", "", "esvaziar o campo apaga o rascunho guardado")
        closeEmpty(editor, field: reopenedField)
    }

    /// Ida e volta: o texto escrito no auxiliar vai ao Buvard por "Colar no Mural…", a galeria do Buvard cola num mural escolhido e o
    /// auxiliar mostra onde o texto foi parar.
    @MainActor
    func testHelperTextIsPastedIntoABoardThroughTheMuralGallery() throws {
        let mural = launch()
        let editor = try helper()

        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).first
        let launched = HelperLocalization.forHelper(at: running?.bundleURL, running: running)
        let window = editor.windows[launched.appName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try skipIfTheHelperKeepsADraft(field)
        write("Comprar pão", in: editor, field: field)

        // ⌘↩ no auxiliar (Arquivo › Colar no Mural…): o rascunho vai para a pasta do grupo e o Buvard abre a galeria.
        editor.typeKey(.return, modifierFlags: .command)
        let gallery = mural.windows["Colar no Mural"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 15), "a galeria do Buvard deveria abrir com o texto do auxiliar")
        let waiting = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 5), "o auxiliar diz que espera a escolha do mural")

        XCTAssertTrue(gallery.buttons["paste-destination-paste"].waitForExistence(timeout: 5))
        XCTAssertFalse(gallery.descendants(matching: .any)["paste-destination-kinds"].firstMatch.exists)
        attachScreen("Galeria do Buvard com o texto do auxiliar")
        mural.activate()
        mural.typeKey(.return, modifierFlags: [])
        let title = mural.textFields["paste-title-field"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Comprar pão")
        mural.buttons["paste-title-confirm"].firstMatch.click()

        let galleryStatus = mural.descendants(matching: .any)["paste-destination-status"].firstMatch
        XCTAssertTrue(galleryStatus.waitForExistence(timeout: 10), "o resultado do colar aparece no Mural")
        let statusText: (XCUIElement) -> String = { element in
            let label = element.label
            return label.isEmpty ? (element.value as? String ?? "") : label
        }
        let pastedInBoard = NSPredicate { _, _ in
            HelperLocalization.ptBR.pastedBoardName(from: statusText(galleryStatus)) != nil
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: pastedInBoard, object: nil)], timeout: 10), .completed,
            "o cartão entrou no mural")
        let board = statusText(galleryStatus)

        // O recibo chega ao auxiliar: a etiqueta diz o mesmo mural, e o texto continua no editor.
        let helperStatus = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        let pastedInHelper = NSPredicate { _, _ in
            launched.pastedBoardName(from: statusText(helperStatus)) != nil
        }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: pastedInHelper, object: nil)], timeout: 10), .completed,
            "o auxiliar diz onde o texto foi colado")
        let helperSays = statusText(helperStatus)
        attachText("Mural: \(board)\nAuxiliar: \(helperSays)", "Resultado do colar")
        let muralBoardName = HelperLocalization.ptBR.pastedBoardName(from: board)
        let helperBoardName = launched.pastedBoardName(from: helperSays)
        XCTAssertNotNil(muralBoardName, "o recibo do Buvard deveria trazer o nome do mural: \(board)")
        XCTAssertEqual(
            helperBoardName, muralBoardName,
            "os dois falam exatamente do mesmo mural: mural=\(board) auxiliar=\(helperSays)")
        XCTAssertEqual(field.value as? String, "Comprar pão", "o texto continua no editor")
        attachScreen("Auxiliar com o recibo do colar")

        closeEmpty(editor, field: field)
    }

    /// "Colar no Mural…" do auxiliar (⌘↩) mostra a galeria no Mural aberto; fechar a galeria sem colar avisa o auxiliar, que sai da
    /// espera e diz "Cancelado no Buvard".
    ///
    /// O caso do Buvard FECHADO (o endereço o abre só com a galeria) não tem teste de interface: o auxiliar roda em sandbox, e o
    /// sistema ignora os argumentos que um app em sandbox passa a outro (`NSWorkspace.OpenConfiguration.arguments`). Sem
    /// `-uiTesting`, o Buvard aberto assim seria o de verdade, com a biblioteca e o iCloud da pessoa. Nenhum teste deve abrir o
    /// Mural fechado a partir do auxiliar.
    @MainActor
    func testHelperHearsTheCancelFromTheMuralGallery() throws {
        let mural = launch()
        let editor = try helper()

        openEditorFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).first
        let launched = HelperLocalization.forHelper(at: running?.bundleURL, running: running)
        let window = editor.windows[launched.appName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try skipIfTheHelperKeepsADraft(field)
        write("Ligar para a obra", in: editor, field: field)

        // ⌘↩ no auxiliar: o endereço chega ao Buvard em teste, já aberto, que mostra a galeria.
        editor.activate()
        editor.typeKey(.return, modifierFlags: .command)
        let gallery = mural.windows["Colar no Mural"].firstMatch
        XCTAssertTrue(gallery.waitForExistence(timeout: 30), "o Buvard deveria mostrar a galeria")
        let waiting = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        XCTAssertTrue(waiting.waitForExistence(timeout: 5), "o auxiliar diz que espera a escolha do mural")
        attachScreen("Galeria aberta pelo auxiliar")

        // Esc fecha a galeria sem colar: o auxiliar recebe o cancelamento.
        mural.activate()
        mural.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(gallery.waitForNonExistence(timeout: 10), "Esc fecha a galeria")
        let helperStatus = window.descendants(matching: .any)["editor-paste-status"].firstMatch
        let cancelled = NSPredicate(
            format: "label CONTAINS %@ OR value CONTAINS %@", launched.cancelledInBuvard, launched.cancelledInBuvard)
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: cancelled, object: helperStatus)], timeout: 10), .completed,
            "o auxiliar diz que o colar foi cancelado")
        attachScreen("Auxiliar depois do cancelamento")
        XCTAssertEqual(field.value as? String, "Ligar para a obra", "o texto continua no editor")

        // O auxiliar sai primeiro (por ⌘Q, com o campo vazio); se fosse o Buvard, o auxiliar sairia junto, no meio da limpeza.
        closeEmpty(editor, field: field)
    }

    /// "Mostrar formatado" (⌃⌘P) no menu Formatar do Editor alterna o modo: a marca do menu não chega ao teste, então a prova é o efeito,
    /// o botão do link desligado no modo Formatado. O menu só existe aqui (no Buvard, o Formatar é do app e não tem o item).
    @MainActor
    func testShowFormattedTogglesTheModeFromTheMenu() throws {
        let editor = try helper()
        launchAlone(editor)
        let window = editor.windows[helperName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15), "a janela do auxiliar deveria abrir")
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try skipIfTheHelperKeepsADraft(field)
        closeEmptyAtTheEnd(editor, field: field)
        write("Oi **negrito**", in: editor, field: field)
        let link = window.descendants(matching: .any)["editor-toolbar-link"].firstMatch
        func waitLinkEnabled(_ expected: Bool, _ message: String) {
            let enabled = XCTNSPredicateExpectation(
                predicate: NSPredicate { _, _ in link.exists && link.isEnabled == expected }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed, message)
        }
        waitLinkEnabled(true, "no modo Markdown o link está ativo")

        editor.typeKey("p", modifierFlags: [.control, .command])
        waitLinkEnabled(false, "⌃⌘P mostra o texto formatado e desliga o link")
        editor.typeKey("p", modifierFlags: [.control, .command])
        waitLinkEnabled(true, "⌃⌘P de novo volta ao Markdown")

        // O mesmo pelo menu Formatar.
        editor.revealedMenuBarItem("Formatar").click()
        editor.menuItems["Mostrar formatado"].firstMatch.click()
        waitLinkEnabled(false, "o item do menu Formatar mostra o texto formatado")
        editor.revealedMenuBarItem("Formatar").click()
        editor.menuItems["Mostrar formatado"].firstMatch.click()
        waitLinkEnabled(true, "o item do menu Formatar volta ao Markdown")
    }

    // MARK: Saída com imagem que ficou de fora do rascunho

    /// Esvazia o campo e sai do auxiliar ao fim do teste, mesmo que ele falhe no meio: o rascunho de teste não fica para a pessoa.
    @MainActor
    private func closeEmptyAtTheEnd(_ editor: XCUIApplication, field: XCUIElement) {
        addTeardownBlock { @MainActor in self.closeEmpty(editor, field: field) }
    }

    /// Guarda o que há na área de transferência e devolve ao fim do teste.
    @MainActor
    private func restorePasteboardAtTheEnd() {
        let saved: [NSPasteboardItem] = (NSPasteboard.general.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
        addTeardownBlock { @MainActor in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects(saved)
        }
    }

    /// Põe um PNG de 16×8 na área de transferência e cola `count` vezes no campo: com mais de 50 imagens, a que passa do teto fica de
    /// fora do rascunho e o aviso do canto aparece.
    @MainActor
    private func pasteImages(_ count: Int, in editor: XCUIApplication, field: XCUIElement) throws {
        let bitmap = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        restorePasteboardAtTheEnd()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(png, forType: .png)
        field.click()
        for _ in 0..<count { editor.typeKey("v", modifierFlags: .command) }
    }

    /// Abre o auxiliar sozinho, vazio, com 51 imagens coladas e o aviso do canto à mostra.
    @MainActor
    private func openWithAnImageLeftOut() throws -> (XCUIApplication, XCUIElement, XCUIElement) {
        let editor = try helper()
        launchAlone(editor)
        let window = editor.windows[helperName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15), "a janela do auxiliar deveria abrir")
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try skipIfTheHelperKeepsADraft(field)
        closeEmptyAtTheEnd(editor, field: field)
        try pasteImages(51, in: editor, field: field)
        let warning = window.descendants(matching: .any)["editor-draft-warning"].firstMatch
        XCTAssertTrue(warning.waitForExistence(timeout: 10), "o aviso do rascunho deveria aparecer")
        return (editor, window, field)
    }

    @MainActor
    func testHelperAsksBeforeQuittingRightAfterTheImageThatDoesNotFit() throws {
        let editor = try helper()
        launchAlone(editor)
        let window = editor.windows[helperName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 15))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        try skipIfTheHelperKeepsADraft(field)
        closeEmptyAtTheEnd(editor, field: field)
        try pasteImages(51, in: editor, field: field)
        // Sem o aviso ainda: a gravação de até 1 s depois não chegou, então só a gravação feita ao sair pode dar a pergunta.
        XCTAssertFalse(window.descendants(matching: .any)["editor-draft-warning"].firstMatch.exists, "o aviso ainda não apareceu")
        // ⌘Q na hora, sem esperar a gravação de até 1 s: a decisão sai da gravação feita ao sair.
        editor.typeKey("q", modifierFlags: .command)
        let leave = editor.buttons["Fechar sem a imagem"].firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout: 10), "a pergunta de sair deveria aparecer")
        XCTAssertNotEqual(editor.state, .notRunning, "o auxiliar segue aberto enquanto a pergunta está na tela")
        editor.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testHelperAsksOnceWhenTheWindowClosesWithAnImageLeftOut() throws {
        let (editor, window, _) = try openWithAnImageLeftOut()
        window.buttons[XCUIIdentifierCloseWindow].click()
        let leave = editor.buttons["Fechar sem a imagem"].firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout: 10), "o diálogo de fechar a janela deveria perguntar")
        leave.click()
        // Pergunta dupla (a da janela e a de sair) deixaria o auxiliar aberto.
        XCTAssertTrue(editor.wait(for: .notRunning, timeout: 15), "o auxiliar sai com uma pergunta só")
        // O rascunho guardado tem 50 imagens: reabre e esvazia.
        launchAlone(editor)
        let reopened = editor.windows[helperName].firstMatch.textViews.firstMatch
        XCTAssertTrue(reopened.waitForExistence(timeout: 15), "o auxiliar abre de novo com o rascunho")
    }

    @MainActor
    func testHelperAsksBeforeQuittingWhileMinimized() throws {
        let (editor, _, _) = try openWithAnImageLeftOut()
        editor.typeKey("m", modifierFlags: .command)
        editor.typeKey("q", modifierFlags: .command)
        let leave = editor.buttons["Fechar sem a imagem"].firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout: 10), "a janela volta do Dock e pergunta")
        let onScreen = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: leave)
        XCTAssertEqual(XCTWaiter.wait(for: [onScreen], timeout: 10), .completed, "o botão está à vista: a janela saiu do Dock")
        editor.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testDraftWarningFitsAtTheMinimumWidth() throws {
        for appearance in ["light", "dark"] {
            let editor = try helper()
            editor.launchArguments = [
                "-ApplePersistenceIgnoreState", "YES", "-editorAsSeparateApp", "YES", "-appAppearance", appearance, "-uiTesting",
            ]
            editor.launchInPortuguese()
            editor.activate()
            let window = editor.windows[helperName].firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 15))
            let field = window.textViews.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            try skipIfTheHelperKeepsADraft(field)
            closeEmptyAtTheEnd(editor, field: field)
            try pasteImages(51, in: editor, field: field)
            let warning = window.descendants(matching: .any)["editor-draft-warning"].firstMatch
            XCTAssertTrue(warning.waitForExistence(timeout: 10), "o aviso do rascunho deveria aparecer")

            // O canto de baixo à direita para a esquerda e para cima, até a janela parar na largura mínima (640 pt).
            let corner = window.coordinate(withNormalizedOffset: .zero).withOffset(
                CGVector(dx: window.frame.width - 2, dy: window.frame.height - 2))
            let target = corner.withOffset(CGVector(dx: -window.frame.width, dy: -150))
            corner.click(forDuration: 0.3, thenDragTo: target)

            let modePicker = window.descendants(matching: .any)["text-editor-mode"].firstMatch
            XCTAssertTrue(modePicker.exists)
            let shot = XCTAttachment(screenshot: window.screenshot())
            shot.name = "Aviso na largura mínima – \(appearance)"
            shot.lifetime = .keepAlways
            add(shot)
            XCTAssertLessThanOrEqual(
                warning.frame.maxY, modePicker.frame.minY, "o aviso fica acima do seletor de modo (y cresce para baixo)")
            XCTAssertLessThanOrEqual(warning.frame.maxX, window.frame.maxX, "o aviso cabe na largura da janela")
            // Cada volta usa um auxiliar novo: sai agora, esvaziando o rascunho, e o fim do teste não encontra nada aberto.
            closeEmpty(editor, field: field)
        }
    }
}
