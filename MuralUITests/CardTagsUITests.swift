import AppKit
import XCTest

/// As etiquetas visíveis: a fileira de cápsulas no cartão do mural (valor do cartão) e na página do cartão (`detail-tags`).
/// As etiquetas não levam "c" minúsculo: a digitação simulada deste Mac perde essa letra nos campos de texto.
final class CardTagsUITests: XCTestCase {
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
        let card = app.buttons["The Cottage"].firstMatch
        if !card.waitForExistence(timeout: 2) {
            let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
            XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
            draftEntry.click()
            XCTAssertTrue(card.waitForExistence(timeout: 10), "o rascunho de exemplo deveria abrir no mural")
            let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
            XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5))
            sidebarButton.click()
            XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
        }
        app.assertDefaultWindowSize()
        return app
    }

    @MainActor
    private func element(_ identifier: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    @MainActor
    private func cardValue(_ card: XCUIElement) -> String {
        card.value as? String ?? ""
    }

    @MainActor
    private func attach(_ app: XCUIApplication, named name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    func testTagsShowOnTheCardAndOnThePageAndGoAwayWhenRemoved() {
        let app = launch()
        let card = app.buttons["Running list of stuff"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        XCTAssertFalse(cardValue(card).contains("Etiquetas"), "sem etiqueta, o cartão não fala de etiquetas")

        card.rightClick()
        app.menuItems["Adicionar etiquetas…"].firstMatch.click()
        let field = app.textFields["tag-editor-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "o editor de etiquetas deveria abrir")
        field.typeText("viagem")
        element("tag-editor-add", in: app).click()
        field.typeText("praia")
        element("tag-editor-add", in: app).click()
        element("tag-editor-save", in: app).click()

        let value = NSPredicate { _, _ in
            let text = self.cardValue(card)
            return text.contains("viagem") && text.contains("praia")
        }
        wait(for: [XCTNSPredicateExpectation(predicate: value, object: nil)], timeout: 5)
        let text = cardValue(card)
        XCTAssertTrue(text.contains("viagem") && text.contains("praia"), "as duas etiquetas no valor: \(text)")
        attach(app, named: "cartao-com-etiquetas")

        card.click()
        let detail = element("detail-tags", in: app)
        XCTAssertTrue(detail.waitForExistence(timeout: 10), "a página deveria mostrar as etiquetas")
        XCTAssertTrue(detail.label.contains("viagem") && detail.label.contains("praia"), "as duas na página: \(detail.label)")
        attach(app, named: "pagina-com-etiquetas")

        // Clicar numa cápsula da página abre o editor; tirar as duas etiquetas e salvar apaga a fileira.
        detail.click()
        XCTAssertTrue(app.textFields["tag-editor-field"].firstMatch.waitForExistence(timeout: 5), "clicar na cápsula abre o editor")
        app.buttons["Remover viagem"].firstMatch.click()
        app.buttons["Remover praia"].firstMatch.click()
        element("tag-editor-save", in: app).click()
        XCTAssertTrue(detail.waitForNonExistence(timeout: 5), "sem etiquetas, a página não mostra a fileira")

        app.buttons["Voltar"].firstMatch.click()
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let gone = NSPredicate { _, _ in !self.cardValue(card).contains("Etiquetas") }
        wait(for: [XCTNSPredicateExpectation(predicate: gone, object: nil)], timeout: 5)
        XCTAssertFalse(cardValue(card).contains("Etiquetas"), "sem etiquetas, o valor do cartão não as cita")
    }
}
