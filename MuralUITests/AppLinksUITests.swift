import AppKit
import XCTest

/// Cartões de app da Apple (Notas, Atalhos, Mapas) criados de verdade: ⌘V com o que o "Copiar Link" deixa na área de transferência
/// e a folha do botão da barra. Sem rede, o mapa pode faltar: o teste não exige a imagem.
final class AppLinksUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(dark: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments =
            ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + (dark ? ["-appAppearance", "dark"] : [])
        app.launch()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        app.assertDefaultWindowSize()
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).hover()
        return app
    }

    @MainActor
    private func openExampleBoardIfNeeded(in app: XCUIApplication) {
        let exampleCard = app.buttons["The Cottage"].firstMatch
        let back = app.buttons["Voltar"].firstMatch
        if exampleCard.waitForExistence(timeout: 2) || back.exists { return }
        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        XCTAssertTrue(exampleCard.waitForExistence(timeout: 10), "o rascunho de exemplo deveria abrir no mural")
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5), "o botão da barra lateral fica ao lado dos semáforos")
        sidebarButton.click()
        XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
    }

    private func pasteLink(_ address: String, name: String? = nil, in app: XCUIApplication) {
        let entry = NSPasteboardItem()
        entry.setString(address, forType: .URL)
        if let name { entry.setString(name, forType: NSPasteboard.PasteboardType("public.url-name")) }
        entry.setString(address, forType: .string)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([entry])
        app.typeKey("v", modifierFlags: .command)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testPastedNotesLinkBecomesNotesCard() throws {
        let app = launch()
        pasteLink("applenotes://showNote?identifier=ABC", name: "Lista de compras", in: app)
        let card = app.buttons["Lista de compras"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com um link do Notas deveria criar o cartão")
        XCTAssertTrue((card.value as? String ?? "").contains("Notas"), "o valor do cartão diz o app: \(String(describing: card.value))")
        attach(app, "notas-claro")
    }

    @MainActor
    func testPastedShortcutLinkShowsRunButtonOnOwnBoard() throws {
        let app = launch()
        pasteLink("shortcuts://run-shortcut?name=Resumo", in: app)
        XCTAssertTrue(app.buttons["Resumo"].waitForExistence(timeout: 5), "⌘V com um link do Atalhos deveria criar o cartão")
        XCTAssertTrue(
            app.descendants(matching: .any)["shortcut-run"].firstMatch.waitForExistence(timeout: 5),
            "no mural próprio o cartão do Atalhos tem o botão Rodar")
        attach(app, "atalhos-claro")
    }

    @MainActor
    func testPastedMapsLinkShowsNameAndAddress() throws {
        let app = launch()
        pasteLink("https://maps.apple.com/place?coordinate=-23.5505,-46.6333&name=Centro&address=S%C3%A3o%20Paulo", in: app)
        let card = app.buttons["Centro"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "⌘V com um link do Mapas deveria criar o cartão")
        let hasAddress = NSPredicate(format: "value CONTAINS %@", "São Paulo")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: hasAddress, object: card)], timeout: 5), .completed)
        // Dá tempo ao MapKit; sem rede a imagem não vem e o cartão mostra o pino de reserva.
        Thread.sleep(forTimeInterval: 3)
        attach(app, "mapas-claro")
    }

    @MainActor
    func testNotesSheetCreatesCard() throws {
        let app = launch()
        let button = app.descendants(matching: .any)["create-app-notes"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10), "a barra tem o botão do Notas")
        button.click()
        let field = app.textFields["app-link-field"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "a folha abre com o campo do link")
        let add = app.buttons["app-link-add"]
        XCTAssertFalse(add.isEnabled, "sem link, Adicionar fica desabilitado")
        field.click()
        field.typeText("applenotes://showNote?identifier=XYZ")
        XCTAssertTrue(add.isEnabled, "com um link do Notas, Adicionar habilita")
        attach(app, "folha-notas")
        add.click()
        XCTAssertTrue(app.buttons["Nota"].waitForExistence(timeout: 5), "o cartão da nota deveria aparecer")
    }

    @MainActor
    func testDarkAppearanceCaptures() throws {
        let app = launch(dark: true)
        pasteLink("applenotes://showNote?identifier=ABC", name: "Lista de compras", in: app)
        XCTAssertTrue(app.buttons["Lista de compras"].waitForExistence(timeout: 5))
        pasteLink("shortcuts://run-shortcut?name=Resumo", in: app)
        XCTAssertTrue(app.buttons["Resumo"].waitForExistence(timeout: 5))
        attach(app, "notas-atalhos-escuro")
    }
}
