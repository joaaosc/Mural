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
        app.launchInPortuguese()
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
        let layout = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        layout.name = "sugestoes-acima-da-lista"
        layout.lifetime = .keepAlways
        add(layout)
        suggestion.click()

        XCTAssertTrue(
            element("search-token-type-foto", in: app).waitForExistence(timeout: 5), "a sugestão vira uma ficha abaixo do campo")
        XCTAssertFalse(suggestion.exists, "com a ficha a barra passa a mostrar resultados, não as sugestões")
    }

    @MainActor
    func testSwitchingSidebarModeDropsTheSearchFocus() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        XCTAssertTrue(
            element("search-suggestion-type-foto", in: app).waitForExistence(timeout: 10), "com o campo em foco aparecem as sugestões")

        chooseSidebarMode("Desenhar", in: app)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "no modo Desenhar a barra não tem o campo de busca")
        chooseSidebarMode("Murais", in: app)

        XCTAssertTrue(
            element("welcome-draft-entry", in: app).waitForExistence(timeout: 10), "de volta a Murais a lista está à mostra")
        XCTAssertTrue(
            element("search-suggestion-type-foto", in: app).waitForNonExistence(timeout: 5),
            "o campo voltou sem o teclado: as sugestões não aparecem sozinhas")
    }

    @MainActor
    private func chooseSidebarMode(_ name: String, in app: XCUIApplication) {
        let label = NSPredicate(format: "label == %@", name)
        var segment = app.radioButtons.matching(label).firstMatch
        if !segment.waitForExistence(timeout: 5) { segment = app.segmentedControls.buttons.matching(label).firstMatch }
        XCTAssertTrue(segment.waitForExistence(timeout: 5), "o seletor da barra lateral tem o segmento \(name)")
        segment.click()
    }

    @MainActor
    func testMuralOpensFromTheListWhileSuggestionsAreShown() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        XCTAssertTrue(
            element("search-suggestion-type-foto", in: app).waitForExistence(timeout: 10), "com o campo em foco aparecem as sugestões")

        // As sugestões empurram a lista para baixo: a linha tem de continuar no lugar até o clique terminar.
        element("welcome-draft-entry", in: app).click()
        XCTAssertTrue(
            app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "com as sugestões à mostra, o clique na linha abre o mural"
        )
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

    @MainActor
    func testSecondTokenCanBeAddedByClick() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        element("search-suggestion-type-foto", in: app).click()
        XCTAssertTrue(element("search-token-type-foto", in: app).waitForExistence(timeout: 5))

        // Com a ficha ativa e o campo em foco, as sugestões continuam à mão para somar outro filtro.
        let color = element("search-suggestion-color-azul", in: app)
        XCTAssertTrue(color.waitForExistence(timeout: 5), "as sugestões compactas aparecem acima dos resultados")
        color.click()
        XCTAssertTrue(element("search-token-color-azul", in: app).waitForExistence(timeout: 5))
        XCTAssertTrue(element("search-token-type-foto", in: app).exists, "a primeira ficha continua")
    }

    @MainActor
    func testGalleryClearSearchButtonResetsTheSearch() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        element("search-suggestion-type-foto", in: app).click()
        XCTAssertTrue(element("search-token-type-foto", in: app).waitForExistence(timeout: 5))

        let clear = element("gallery-clear-search", in: app)
        XCTAssertTrue(clear.waitForExistence(timeout: 10), "a galeria filtrada oferece Limpar Busca")
        clear.click()
        XCTAssertTrue(clear.waitForNonExistence(timeout: 5))
        XCTAssertFalse(element("search-token-type-foto", in: app).exists, "limpar na galeria também tira as fichas do campo")
    }

    /// Clicar num resultado que é um cartão solto leva o mural até ele e o marca: o foco de luz (um véu sem cliques e fora da
    /// acessibilidade) entra e sai sozinho. A captura da janela fica anexada para conferir a posição do
    /// recorte em volta do cartão.
    @MainActor
    func testRevealingAFreeCardFromTheSearchSelectsIt() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        // Um termo só do título: achado no texto de uma nota, o clique abre a página dela já buscando o termo (`noteSearch`), e
        // "Philosophy", que está no título e no texto de "Design Philosophy", abria a nota em vez de revelar o cartão no mural.
        field.typeText("Alpha")

        let hit = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'search-hit-'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 20), "a busca deveria achar o cartão")
        hit.click()

        let card = app.buttons["Alpha"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "o mural abre no cartão achado")
        Thread.sleep(forTimeInterval: 0.35)
        let during = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        during.name = "foco-de-luz"
        during.lifetime = .keepAlways
        add(during)

        // A revelação marca o cartão, e o foco de luz não impede nada disso.
        let bar = element("selection-bar", in: app)
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "o cartão achado fica marcado")
    }

    /// O mesmo para um cartão dentro de uma pasta: o clique abre a pasta, o cartão aparece e o foco de luz cai em volta dele.
    @MainActor
    func testRevealingACardInsideAFolderFromTheSearchShowsIt() {
        let app = launch()
        let field = searchField(in: app)
        field.click()
        field.typeText("Chairs")

        let hit = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'search-hit-'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 20), "a busca deveria achar o cartão")
        hit.click()

        let card = app.buttons["Chairs and their Surroundings"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "a pasta abre no cartão achado")
        Thread.sleep(forTimeInterval: 0.45)
        let during = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        during.name = "foco-de-luz-na-pasta"
        during.lifetime = .keepAlways
        add(during)

        XCTAssertTrue(element("selection-bar", in: app).waitForExistence(timeout: 5), "o cartão achado fica marcado")
    }

    @MainActor
    func testSearchShortcutWithHiddenSidebarFocusesTheField() {
        let app = launch()
        _ = searchField(in: app)
        // ⌃⌘S esconde a barra lateral; ⌥⌘F a mostra de novo e põe o foco no campo.
        app.typeKey("s", modifierFlags: [.command, .control])
        XCTAssertTrue(app.textFields["sidebar-search"].firstMatch.waitForNonExistence(timeout: 5), "a barra deveria esconder")
        app.typeKey("f", modifierFlags: [.command, .option])
        XCTAssertTrue(
            element("search-suggestion-type-foto", in: app).waitForExistence(timeout: 10),
            "⌥⌘F mostra a barra e foca o campo, com as sugestões")
    }
}
