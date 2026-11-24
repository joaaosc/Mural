import XCTest

/// Prova visual da régua de tamanho e de letra dos cartões: abre o mural de exemplo com um cartão de cada tipo
/// (`-uiTestingCardTour`) e anexa a captura da janela, no claro e no escuro, no tamanho real e ajustada à janela.
final class CardRulerUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testCardTourLight() throws {
        try captureTour(dark: false)
    }

    @MainActor
    func testCardTourDark() throws {
        try captureTour(dark: true)
    }

    @MainActor
    private func captureTour(dark: Bool) throws {
        let app = XCUIApplication()
        // Os pares de preferência vêm antes de "-uiTesting": depois dele, o macOS os leria como valor daquele argumento.
        var arguments = ["-ApplePersistenceIgnoreState", "YES"]
        if dark { arguments += ["-appAppearance", "dark"] }
        arguments += ["-uiTestingWindowWidth", "1500", "-uiTesting", "-uiTestingCardTour"]
        app.launchArguments = arguments
        app.launch()
        app.activate()
        let entry = app.buttons["welcome-draft-entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "o mural de exemplo deveria estar na barra lateral")
        entry.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 15), "o mural de exemplo não abriu")
        let sidebar = app.buttons["murals-sidebar-button"].firstMatch
        if sidebar.waitForExistence(timeout: 5), app.textFields["sidebar-search"].firstMatch.exists { sidebar.click() }
        let name = dark ? "escuro" : "claro"
        attach(app, "cartoes-\(name)-real")
        // "Ajustar à Janela" na barra: mostra o mural inteiro de uma vez.
        let fit = app.descendants(matching: .any)["toolbar-fit"].firstMatch
        XCTAssertTrue(fit.waitForExistence(timeout: 5), "o botão Ajustar à Janela deveria estar na barra")
        fit.click()
        Thread.sleep(forTimeInterval: 1.0)
        attach(app, "cartoes-\(name)-ajustado")
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
