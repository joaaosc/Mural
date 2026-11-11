import XCTest

/// O editor do tema próprio nos Ajustes: arrastar a roda muda a amostra do editor e, ao soltar, o tema do app guarda a
/// receita; a gravação é provada relançando o app com `-uiTestingKeep`, que reabre sem apagar e lê a receita das
/// preferências de teste (`com.joaocosta.Mural.uitests`, nunca as reais).
final class CustomThemeLiveUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(keeping: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // Argumentos literais: a biblioteca real nunca é aberta.
        app.launchArguments =
            keeping ? ["-ApplePersistenceIgnoreState", "YES", "-uiTestingKeep"] : ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launch()
        app.activate()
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
