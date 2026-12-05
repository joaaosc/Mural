import XCTest

/// Os links da política de privacidade e do suporte dentro do app (diretriz 5.1.1(i) da App Store): no menu Ajuda e nos Ajustes.
/// Nenhum teste clica nos links, porque abririam o navegador: só confere que existem.
final class HelpMenuUITests: XCTestCase {
    @MainActor
    private func launch(extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES"] + extra + ["-uiTesting"]
        addTeardownBlock { @MainActor in app.terminate() }
        app.launchInPortuguese()
        app.activate()
        return app
    }

    /// O item de menu pelo id ou, se o sistema não o repassar ao item, pelo título.
    @MainActor
    private func menuItem(_ app: XCUIApplication, id: String, title: String) -> XCUIElement {
        app.menuItems.matching(NSPredicate(format: "identifier == %@ OR title == %@", id, title)).firstMatch
    }

    @MainActor
    func testHelpMenuHasPrivacyPolicyAndSupport() throws {
        continueAfterFailure = false
        let app = launch()
        app.revealedMenuBarItem("Ajuda").click()
        XCTAssertTrue(
            menuItem(app, id: "help-privacy-policy", title: "Política de Privacidade").waitForExistence(timeout: 5),
            "o menu Ajuda tem o item Política de Privacidade")
        XCTAssertTrue(
            menuItem(app, id: "help-support", title: "Suporte do Buvard").waitForExistence(timeout: 5),
            "o menu Ajuda tem o item Suporte do Buvard")
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testGeneralSettingsHasPrivacyPolicyLink() throws {
        continueAfterFailure = false
        let app = launch(extra: ["-settingsTab", "general"])
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(
            app.descendants(matching: .any)["settings-privacy-policy"].firstMatch.waitForExistence(timeout: 10),
            "Ajustes ▸ Geral tem o link da Política de Privacidade")
        app.typeKey("w", modifierFlags: .command)
    }
}
