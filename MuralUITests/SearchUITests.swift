import AppKit
import XCTest

/// A busca única da barra lateral: um campo, sugestões com o campo vazio em foco, fichas, resultados e Esc.
/// A palavra "Chairs" vem do rascunho de exemplo. Evita-se o "c" minúsculo digitado: a digitação simulada perde essa letra neste Mac.
final class SearchUITests: XCTestCase {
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
        app.assertDefaultWindowSize()
        return app
    }

    @MainActor
    private func searchField(in app: XCUIApplication) -> XCUIElement {
        let field = app.textFields["sidebar-search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o campo de busca")
        return field
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    func testTypingShowsSummaryAndGroups() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        field.typeText("Chairs")

        XCTAssertTrue(element("search-summary", in: app).waitForExistence(timeout: 20), "a busca deveria resumir os resultados")
        let group = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'search-group-'"))
            .firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5), "os cartões vêm agrupados por mural")
    }

    @MainActor
    func testEmptyFocusedFieldOffersSuggestionsAndTokenFilters() {
        let app = launch()
        let field = searchField(in: app)
        field.click()

        let suggestion = element("search-suggestion-type-foto", in: app)
        XCTAssertTrue(suggestion.waitForExistence(timeout: 10), "com o campo vazio em foco aparecem as sugestões")
        XCTAssertTrue(element("search-advanced", in: app).exists, "a busca avançada fica recolhida logo abaixo")
        suggestion.click()

        XCTAssertTrue(
            element("search-token-type-foto", in: app).waitForExistence(timeout: 5), "a sugestão vira uma ficha abaixo do campo")
        XCTAssertFalse(suggestion.exists, "com a ficha a barra passa a mostrar resultados, não as sugestões")
    }

    @MainActor
    func testEscapeClearsTextAndTokensAndBringsBackTheList() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        element("search-suggestion-type-foto", in: app).click()
        field.typeText("Chairs")
        XCTAssertTrue(element("search-token-type-foto", in: app).exists)

        app.typeKey(.escape, modifierFlags: [])

        XCTAssertTrue(
            element("welcome-draft-entry", in: app).waitForExistence(timeout: 5), "Esc devolve a lista de murais")
        XCTAssertFalse(element("search-token-type-foto", in: app).exists, "Esc também tira as fichas")
    }

    @MainActor
    func testSearchShortcutFocusesTheField() {
        let app = launch()
        _ = searchField(in: app)
        app.typeKey("f", modifierFlags: [.command, .option])
        XCTAssertTrue(
            element("search-suggestion-type-foto", in: app).waitForExistence(timeout: 10), "⌥⌘F põe o foco no campo e abre as sugestões")
    }
}
