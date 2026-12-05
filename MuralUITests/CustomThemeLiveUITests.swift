import XCTest

/// O popover de tema da barra e o editor do tema próprio: arrastar a roda muda a amostra e, ao soltar, o tema do app guarda
/// a receita (a gravação é provada relançando o app com `-uiTestingKeep`, que reabre sem apagar e lê a receita das
/// preferências de teste, `com.joaocosta.Mural.uitests`, nunca as reais); um valor digitado no campo leva o controle e a
/// amostra; o popover abre com o editor fechado e o rodapé à vista, no claro e no escuro; e nos Ajustes a mesma linha abre
/// o editor.
final class CustomThemeLiveUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(keeping: Bool = false, appearance: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // Argumentos literais: a biblioteca real nunca é aberta.
        app.launchArguments =
            keeping ? ["-ApplePersistenceIgnoreState", "YES", "-uiTestingKeep"] : ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        if let appearance { app.launchArguments.insert(contentsOf: ["-appAppearance", appearance], at: 0) }
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        // Sem abas, a janela abre com a barra lateral e o rascunho de exemplo: abre-o, para a barra ter o botão de tema.
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho deveria abrir no mural")
        return app
    }

    /// O popover de tema da barra (nos Ajustes o formulário rola e o editor fica abaixo da dobra, onde o teste não alcança).
    @MainActor
    private func openThemePopover(_ app: XCUIApplication) {
        let button = app.buttons["toolbar-theme"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.click()
    }

    @MainActor
    func testDraggingTheWheelChangesTheSampleAndReleaseKeepsTheRecipe() throws {
        let app = launch()
        openThemePopover(app)
        let custom = app.buttons["theme-custom"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        custom.click()

        let sample = app.descendants(matching: .any)["theme-custom-sample"].firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 5), "o editor mostra a amostra do rascunho")
        // A receita das preferências de teste sobrevive entre rodadas: devolve a encontrada e o tema do mural ao padrão.
        let original = sample.label
        addTeardownBlock { @MainActor [self] in
            let app = XCUIApplication()
            guard app.state != .notRunning else { return }
            restoreRecipe(from: original, in: app)
            let reset = app.buttons["Usar o padrão do app"].firstMatch
            if reset.exists, reset.isHittable { reset.click() }
        }
        let wheel = app.descendants(matching: .any)["theme-custom-wheel"].firstMatch
        XCTAssertTrue(wheel.isHittable, "a roda está à vista no popover")
        let before = sample.label

        // Do centro até perto da borda: o matiz e a saturação mudam durante o arrasto. Se a receita encontrada já for a do
        // primeiro destino (sobra de uma rodada anterior), o segundo, em outro ângulo, garante a mudança.
        let changed = NSPredicate { _, _ in sample.label != before }
        var didChange = false
        for end in [CGVector(dx: 0.85, dy: 0.5), CGVector(dx: 0.5, dy: 0.15)] where !didChange {
            let start = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.click(
                forDuration: 0.1, thenDragTo: wheel.coordinate(withNormalizedOffset: end), withVelocity: 150,
                thenHoldForDuration: 0.5)
            didChange =
                XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 5) == .completed
        }
        XCTAssertTrue(didChange, "arrastar a roda muda a amostra (era \(before))")
        let afterDrag = sample.label
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = "editor-do-tema-proprio"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Fecha o app e o reabre sem apagar nada: só uma receita realmente gravada volta no editor.
        app.typeKey(.escape, modifierFlags: [])
        app.terminate()
        let relaunched = launch(keeping: true)
        openThemePopover(relaunched)
        let reopened = relaunched.descendants(matching: .any)["theme-custom-sample"].firstMatch
        if !reopened.waitForExistence(timeout: 3) { relaunched.buttons["theme-custom"].firstMatch.click() }
        XCTAssertTrue(reopened.waitForExistence(timeout: 10))
        XCTAssertEqual(reopened.label, afterDrag, "a receita do arrasto foi gravada e voltou depois de relançar o app")
        relaunched.typeKey(.escape, modifierFlags: [])
    }

    /// Escolhe "Personalizado" (o que abre o editor) e devolve a amostra do rascunho. A receita das preferências de teste
    /// sobrevive entre rodadas: a encontrada volta no fim, e o mural volta ao tema padrão.
    @MainActor
    private func openCustomEditor(_ app: XCUIApplication) -> XCUIElement {
        let custom = app.buttons["theme-custom"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5), "o tema próprio tem a linha dele sob a grade")
        let sample = app.descendants(matching: .any)["theme-custom-sample"].firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 5), "a linha mostra a amostra do rascunho")
        let original = sample.label
        addTeardownBlock { @MainActor [self] in
            let app = XCUIApplication()
            guard app.state != .notRunning else { return }
            restoreRecipe(from: original, in: app)
            let reset = app.buttons["theme-use-default"].firstMatch
            if reset.exists, reset.isEnabled { reset.click() }
        }
        custom.click()
        XCTAssertTrue(
            app.descendants(matching: .any)["theme-custom-wheel"].firstMatch.waitForExistence(timeout: 5),
            "escolher Personalizado abre o editor ali mesmo")
        return sample
    }

    @MainActor
    private func waitUntil(_ message: String, timeout: TimeInterval = 5, _ condition: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in condition() }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: timeout), .completed, message)
    }

    @MainActor
    private func attachWindow(of app: XCUIApplication, named name: String) {
        // A janela dá o contexto; o popover sozinho, em resolução cheia, é onde se julgam texto e bordas.
        for (prefix, element) in [("janela", app.windows.firstMatch), ("popover", app.popovers.firstMatch)] where element.exists {
            let attachment = XCTAttachment(screenshot: element.screenshot())
            attachment.name = "\(prefix)-\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    /// Um número digitado no campo vale ao confirmar: o controle deslizante e a amostra o acompanham, o que passa da faixa é
    /// preso a ela e o que não é número devolve o valor que estava.
    @MainActor
    func testTypingAValueMovesTheSliderAndTheSample() throws {
        let app = launch()
        openThemePopover(app)
        let sample = openCustomEditor(app)
        let field = app.textFields["theme-custom-hue-field"].firstMatch
        let slider = app.sliders["theme-custom-hue"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "cada controle tem um campo com o valor exato")
        func type(_ text: String) {
            field.click()
            app.typeKey("a", modifierFlags: .command)
            app.typeText(text + "\r")
        }
        // O valor do controle chega ao teste como número (o falado, "200 graus", é só do VoiceOver).
        func hue() -> Double? { (slider.value as? NSNumber)?.doubleValue ?? (slider.value as? String).flatMap(Double.init) }
        // Um matiz diferente do encontrado, para a mudança aparecer.
        let target = sample.label.contains("matiz 200 graus") ? 80 : 200
        type("\(target)")
        waitUntil("o controle vai ao valor digitado (está em \(String(describing: slider.value)))") { hue() == Double(target) }
        XCTAssertTrue(sample.label.contains("matiz \(target) graus"), "a amostra segue o campo: \(sample.label)")
        XCTAssertEqual(field.value as? String, "\(target)°", "o campo mostra o valor com a unidade")

        type("999")
        waitUntil("o que passa da faixa é preso a ela (controle em \(String(describing: slider.value)))") { hue() == 359 }
        XCTAssertEqual(field.value as? String, "359°", "o campo é reescrito com o valor ajustado")

        type("abc")
        waitUntil("texto que não é número devolve o valor que estava (campo em \(String(describing: field.value)))") {
            (field.value as? String) == "359°"
        }
        XCTAssertEqual(hue(), 359)
        attachWindow(of: app, named: "campo-digitado")
    }

    @MainActor
    func testPopoverOpensCompactAndKeepsTheFooterInViewLight() throws { try checkPopoverLayout(appearance: "light") }

    @MainActor
    func testPopoverOpensCompactAndKeepsTheFooterInViewDark() throws { try checkPopoverLayout(appearance: "dark") }

    /// Sem tema próprio em uso o editor começa fechado; aberto, o popover cresce (ou rola) e o rodapé segue dentro dele.
    @MainActor
    private func checkPopoverLayout(appearance: String) throws {
        let app = launch(appearance: appearance)
        openThemePopover(app)
        let popover = app.popovers.firstMatch
        XCTAssertTrue(popover.waitForExistence(timeout: 5))
        let footer = app.buttons["theme-use-default"].firstMatch
        let wheel = app.descendants(matching: .any)["theme-custom-wheel"].firstMatch
        XCTAssertTrue(app.buttons["theme-custom"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(wheel.exists, "sem tema próprio em uso, o editor começa fechado")
        XCTAssertFalse(footer.isEnabled, "o mural já segue o padrão do app")
        XCTAssertTrue(popover.frame.contains(footer.frame), "o rodapé fica dentro do popover: \(footer.frame) em \(popover.frame)")
        let closed = popover.frame
        attachWindow(of: app, named: "fechado-\(appearance)")

        _ = openCustomEditor(app)
        waitUntil("abrir o editor aumenta o popover (era \(closed), está \(popover.frame))") { popover.frame.height > closed.height + 50 }
        XCTAssertEqual(popover.frame.width, closed.width, accuracy: 1, "a largura não muda quando o editor abre")
        XCTAssertTrue(footer.isEnabled, "com tema próprio, dá para voltar ao padrão do app")
        XCTAssertTrue(popover.frame.contains(footer.frame), "o rodapé segue à vista: \(footer.frame) em \(popover.frame)")
        for id in ["theme-custom-hue-field", "theme-custom-saturation-field", "theme-custom-depth-field", "theme-custom-reset"] {
            XCTAssertTrue(app.descendants(matching: .any)[id].firstMatch.exists, "\(id) faz parte do editor")
        }
        attachWindow(of: app, named: "aberto-\(appearance)")
    }

    /// Nos Ajustes o seletor é o mesmo: a linha do tema próprio fica sob a grade, escolhe "Personalizado" como padrão do app
    /// e abre o editor ali. O tema padrão é uma preferência (a dos testes): o neutro volta em qualquer desfecho.
    @MainActor
    func testSettingsCustomRowOpensTheEditorInPlace() throws {
        let app = launch()
        app.typeKey(",", modifierFlags: .command)
        let general = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ OR title == %@", "Geral", "Geral"))
            .matching(NSPredicate(format: "elementType != %d", XCUIElement.ElementType.staticText.rawValue)).firstMatch
        XCTAssertTrue(general.waitForExistence(timeout: 10), "a aba Geral dos Ajustes deveria existir")
        general.click()
        let custom = app.buttons["settings-theme-custom"].firstMatch
        let neutral = app.buttons["settings-theme-neutral"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5), "o tema próprio tem a linha dele sob a grade")
        let settings = app.windows.containing(.button, identifier: "settings-theme-custom").firstMatch
        /// Leva o elemento à vista andando com o Tab: o formulário rola até o controle com o foco. A rolagem sintética do teste
        /// (pelo elemento ou por coordenada, nos dois sentidos) não move o formulário dos Ajustes.
        func reveal(_ element: XCUIElement) {
            for _ in 0..<80 where !element.isHittable { app.typeKey(.tab, modifierFlags: []) }
        }
        func attach(_ name: String) {
            let attachment = XCTAttachment(screenshot: settings.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning, neutral.exists, !neutral.isSelected else { return }
            reveal(neutral)
            if neutral.isHittable { neutral.click() } else { neutral.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).click() }
        }
        reveal(custom)
        attach("ajustes-fechado")
        // Com a navegação por teclado do macOS desligada o Tab não passa pelos botões, e o formulário não rola.
        try XCTSkipUnless(custom.isHittable, "a linha do tema próprio não entrou na vista: \(custom.frame) em \(settings.frame)")
        custom.click()
        let saturation = app.sliders["settings-theme-custom-saturation"].firstMatch
        XCTAssertTrue(saturation.waitForExistence(timeout: 5), "escolher Personalizado abre o editor ali mesmo")
        XCTAssertTrue(custom.isSelected, "a linha fica marcada como o tema em uso")
        reveal(saturation)
        attach("ajustes-aberto")
        XCTAssertTrue(saturation.isHittable, "o editor aberto cabe na rolagem dos Ajustes: \(saturation.frame)")
    }

    /// Só com o teclado (navegação por teclado do macOS ligada): o foco nasce na amostra do tema em uso, o Tab passa pelas
    /// amostras e chega ao triângulo, que abre o editor sem trocar o tema, e a parada seguinte é a linha, que o escolhe.
    @MainActor
    func testKeyboardAloneOpensAndChoosesTheCustomTheme() throws {
        let app = launch()
        openThemePopover(app)
        let custom = app.buttons["theme-custom"].firstMatch
        let wheel = app.descendants(matching: .any)["theme-custom-wheel"].firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        let current = app.descendants(matching: .any)["theme-current"].firstMatch
        try XCTSkipUnless(current.label.contains("(Neutro)"), "o padrão dos testes não é o neutro: \(current.label)")
        addTeardownBlock { @MainActor in
            let app = XCUIApplication()
            guard app.state != .notRunning else { return }
            let reset = app.buttons["theme-use-default"].firstMatch
            if reset.exists, reset.isEnabled { reset.click() }
        }
        // O foco é pedido de novo quando o popover assenta: espera passar antes de andar com o Tab.
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "o popover assenta")], timeout: 1)
        // Da primeira amostra (Neutro) à última são 13 paradas; a seguinte é o triângulo.
        for _ in 0..<14 { app.typeKey(.tab, modifierFlags: []) }
        app.typeKey(.space, modifierFlags: [])
        try XCTSkipUnless(wheel.waitForExistence(timeout: 3), "navegação por teclado desligada neste Mac: o Tab não chegou ao triângulo")
        XCTAssertFalse(custom.isSelected, "o triângulo só abre o editor; o tema em uso não muda")
        app.typeKey(.tab, modifierFlags: [])
        app.typeKey(.space, modifierFlags: [])
        waitUntil("a parada seguinte ao triângulo é a linha, e o espaço escolhe o tema próprio") { custom.isSelected }
        XCTAssertTrue(current.label.contains("Personalizado"), "o título da seção diz o tema em uso: \(current.label)")
    }

    /// Põe os três controles nos números do rótulo da amostra ("matiz 120 graus, saturação 30%, profundidade 30%").
    @MainActor
    private func restoreRecipe(from label: String, in app: XCUIApplication) {
        let numbers = label.split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }
        guard numbers.count == 3 else { return }
        if !app.descendants(matching: .any)["theme-custom-hue"].firstMatch.exists {
            let button = app.buttons["toolbar-theme"].firstMatch
            guard button.exists else { return }
            button.click()
        }
        let positions = [
            ("theme-custom-hue", numbers[0] / 359), ("theme-custom-saturation", numbers[1] / 100 / 0.6),
            ("theme-custom-depth", numbers[2] / 100),
        ]
        for (id, position) in positions {
            let slider = app.sliders[id].firstMatch
            if slider.exists { slider.adjust(toNormalizedSliderPosition: min(max(position, 0), 1)) }
        }
    }
}
