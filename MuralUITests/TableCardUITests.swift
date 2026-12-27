import AppKit
import XCTest

/// Células coladas viram tabela, dois cliques a mostram como gráfico, o editor muda o tipo e o ⌘Z volta.
final class TableCardUITests: XCTestCase {
    private var previousText: String?

    override func setUpWithError() throws {
        continueAfterFailure = false
        previousText = NSPasteboard.general.string(forType: .string)
    }

    override func tearDown() {
        NSPasteboard.general.clearContents()
        if let previousText { NSPasteboard.general.setString(previousText, forType: .string) }
        super.tearDown()
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        let card = app.buttons["The Cottage"].firstMatch
        if !card.waitForExistence(timeout: 2) {
            let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
            XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
            draftEntry.click()
            XCTAssertTrue(card.waitForExistence(timeout: 10), "o rascunho de exemplo deveria abrir no mural")
        }
        return app
    }

    @MainActor
    private func choose(_ title: String, on card: XCUIElement, in app: XCUIApplication) throws {
        card.rightClick()
        let query = app.menuItems.matching(NSPredicate(format: "title == %@", title))
        let shown = NSPredicate { _, _ in query.allElementsBoundByIndex.contains { $0.isHittable } }
        wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 5)
        try XCTUnwrap(query.allElementsBoundByIndex.first { $0.isHittable }).click()
    }

    @MainActor
    private func keepScreenshot(_ name: String, of app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testExportPanelNamesTheCSVFile() throws {
        let app = launch()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Mês\tValor\r\nJaneiro\t1,5\r\nFevereiro\t2,5", forType: .string)
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["Tabela"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "as células coladas deveriam virar um cartão de tabela")

        try choose("Exportar", on: card, in: app)
        app.menuItems["CSV…"].firstMatch.click()
        let name = app.sheets.firstMatch.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10), "o painel de salvar deveria descer na janela")
        XCTAssertEqual(name.value as? String, "Tabela.csv")
        keepScreenshot("painel-csv", of: app)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(name.waitForNonExistence(timeout: 5), "Esc deveria fechar o painel")
    }

    @MainActor
    func testPastedCellsBecomeTableThenChart() throws {
        let app = launch()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("Mês\tValor (R$)\r\nJaneiro\t1.234,56\r\nFevereiro\t2.345,60\r\nMarço\t987,65", forType: .string)
        app.typeKey("v", modifierFlags: .command)
        let card = app.buttons["Tabela"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "as células coladas deveriam virar um cartão de tabela")
        keepScreenshot("tabela", of: app)

        try choose("Mostrar como Gráfico", on: card, in: app)
        keepScreenshot("grafico-barras", of: app)

        try choose("Editar Gráfico…", on: card, in: app)
        let title = app.textFields["chart-title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5), "o editor de gráfico deveria abrir")
        app.radioButtons["Pizza"].firstMatch.click()
        title.click()
        title.typeText("Vendas do trimestre")
        keepScreenshot("editor", of: app)
        app.buttons["chart-save"].firstMatch.click()
        XCTAssertTrue(
            app.buttons["Vendas do trimestre"].firstMatch.waitForExistence(timeout: 5), "o cartão deveria mostrar o título do gráfico")
        keepScreenshot("grafico-pizza", of: app)

        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(card.waitForExistence(timeout: 5), "um ⌘Z deveria devolver o gráfico de barras, sem o título")
    }
}
