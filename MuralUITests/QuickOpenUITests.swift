import AppKit
import XCTest

/// O Abrir Rápido (⌘K): painel flutuante com busca aproximada sobre murais, cartões do mural aberto e comandos.
/// A digitação simulada perde o "c" minúsculo neste Mac: as consultas começam por maiúscula.
final class QuickOpenUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre o app com o mural de exemplo aberto pela barra lateral.
    @MainActor
    private func launchWithExampleBoard(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par vem antes de "-uiTesting": depois dele, o macOS o leria como valor daquele argumento.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"] + extraArguments
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o rascunho de exemplo")
        draft.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o mural de exemplo abriu")
        return app
    }

    @MainActor
    private func openQuickOpen(in app: XCUIApplication) -> XCUIElement {
        app.typeKey("k", modifierFlags: .command)
        let field = app.textFields["quick-open-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "⌘K abre o painel com o campo")
        return field
    }

    /// ⌘K, parte do nome de um cartão que está dentro de uma pasta, ↩: a pasta abre e o cartão fica marcado. Esc fecha o painel.
    /// A busca é por letras na ordem ("Chairs and"), e a primeira linha é o cartão, com a pasta como contexto.
    @MainActor
    func testQuickOpenRevealsCardInsideFolderByFuzzyName() throws {
        let app = launchWithExampleBoard()

        let field = openQuickOpen(in: app)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Esc fecha o painel")

        _ = openQuickOpen(in: app)
        field.typeText("Chairs and")
        let first = app.buttons["quick-open-row-0"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "o cartão aparece na lista")
        XCTAssertTrue(first.label.hasPrefix("Chairs and their Surroundings, cartão"), "primeira linha: \(first.label)")
        XCTAssertTrue(first.label.hasSuffix("selecionado"), "a primeira linha já vem escolhida: \(first.label)")
        app.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "↩ fecha o painel")
        XCTAssertTrue(app.buttons["Voltar"].waitForExistence(timeout: 10), "a pasta do cartão abriu")
        let card = app.buttons["Chairs and their Surroundings"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertTrue(card.isSelected, "o cartão fica marcado")
    }

    /// A primeira linha já vem escolhida e ↓ passa a escolha para a seguinte.
    @MainActor
    func testQuickOpenArrowKeysMoveTheSelection() throws {
        let app = launchWithExampleBoard()

        let field = openQuickOpen(in: app)
        field.typeText("Novo")
        let first = app.buttons["quick-open-row-0"].firstMatch
        let second = app.buttons["quick-open-row-1"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 5), "há mais de um comando que começa por Novo")
        XCTAssertTrue(first.label.hasSuffix("selecionado"), "a primeira linha já vem escolhida: \(first.label)")
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(second.label.hasSuffix("selecionado"), "↓ passa a escolha para a segunda linha: \(second.label)")
        XCTAssertFalse(first.label.hasSuffix("selecionado"))
    }

    /// Evidência visual: a janela com o painel aberto e uma consulta, na aparência clara e na escura.
    @MainActor
    func testQuickOpenPanelScreenshotsInLightAndDark() throws {
        for (name, extra) in [("claro", ["-appAppearance", "light"]), ("escuro", ["-appAppearance", "dark"])] {
            let app = launchWithExampleBoard(extraArguments: extra)
            let field = openQuickOpen(in: app)
            field.typeText("Cottag")
            XCTAssertTrue(app.buttons["quick-open-row-0"].firstMatch.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.6)
            let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            attachment.name = "abrir-rapido-\(name)"
            attachment.lifetime = .keepAlways
            add(attachment)
            app.typeKey(.escape, modifierFlags: [])
        }
    }
}
