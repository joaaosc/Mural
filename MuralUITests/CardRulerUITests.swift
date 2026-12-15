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
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize(width: 1500)
        let entry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 20), "o mural de exemplo deveria estar na barra lateral")
        entry.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 15), "o mural de exemplo não abriu")
        let sidebar = app.buttons["murals-sidebar-button"].firstMatch
        if sidebar.waitForExistence(timeout: 5), app.textFields["sidebar-search"].firstMatch.exists { sidebar.click() }
        let name = dark ? "escuro" : "claro"
        attach(app, "cartoes-\(name)-real")
        // Visualizar › Ajustar à Janela mostra o mural inteiro de uma vez (o botão da barra só existe na paleta de personalização).
        chooseMenuCommand("Ajustar à Janela", in: app)
        Thread.sleep(forTimeInterval: 1.0)
        attach(app, "cartoes-\(name)-ajustado")
    }

    /// Escolhe um comando da barra de menus, achando o menu pelo comando. A barra fica oculta até o ponteiro chegar ao topo; o
    /// item é procurado só no menu aberto, porque o menu de zoom da barra da janela tem um item de mesmo nome.
    @MainActor
    private func chooseMenuCommand(_ title: String, in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: title).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o comando \(title) deveria estar em um menu da barra")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "o menu deveria aparecer no topo da tela")
        menu.click()
        menu.menuItems[title].firstMatch.click()
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
