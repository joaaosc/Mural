import XCTest

/// O editor do tema próprio nos Ajustes: arrastar a roda muda a amostra do editor e, ao soltar, o tema do app guarda a
/// receita (provado reabrindo os Ajustes: o editor nasce da receita que o `ThemeStore` tem).
final class CustomThemeLiveUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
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
        // O tema do mural volta a seguir o padrão do app em qualquer desfecho.
        addTeardownBlock { @MainActor in
            guard app.state != .notRunning else { return }
            let reset = app.buttons["Usar o padrão do app"].firstMatch
            if reset.exists, reset.isHittable { reset.click() }
        }
        custom.click()

        let sample = app.descendants(matching: .any)["theme-custom-sample"].firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 5), "o editor mostra a amostra do rascunho")
        let wheel = app.descendants(matching: .any)["theme-custom-wheel"].firstMatch
        XCTAssertTrue(wheel.isHittable, "a roda está à vista no popover")
        let before = sample.label

        // Do centro até perto da borda: o matiz e a saturação mudam durante o arrasto.
        let start = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = wheel.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.click(forDuration: 0.1, thenDragTo: end, withVelocity: 150, thenHoldForDuration: 0.5)
        let changed = NSPredicate { _, _ in sample.label != before }
        XCTAssertEqual(
            XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: nil)], timeout: 10), .completed,
            "arrastar a roda muda a amostra (era \(before))")
        let afterDrag = sample.label
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = "editor-do-tema-proprio"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Fecha e reabre o popover: o editor nasce da receita que o tema do app tem, a do fim do arrasto.
        app.typeKey(.escape, modifierFlags: [])
        openThemePopover(app)
        let reopened = app.descendants(matching: .any)["theme-custom-sample"].firstMatch
        XCTAssertTrue(reopened.waitForExistence(timeout: 10))
        XCTAssertEqual(reopened.label, afterDrag, "ao soltar, o tema do app guarda a receita do arrasto")
        app.typeKey(.escape, modifierFlags: [])
    }
}
