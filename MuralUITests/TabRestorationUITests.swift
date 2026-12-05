import AppKit
import XCTest

/// As abas abertas voltam depois de sair do app com ⌘Q e abri-lo de novo (o retrato das abas fica guardado no estado da janela).
///
/// Só roda com `TEST_RUNNER_MURAL_RESTORE=1` (sem a variável o teste se pula): ele liga a restauração de janelas do macOS, que
/// lê e grava o estado guardado do MESMO identificador do app de verdade, e assim mexe nas janelas que a pessoa reabre. O defeito
/// que ele investigava não se reproduziu; fica para rodar a pedido:
/// `TEST_RUNNER_MURAL_RESTORE=1 scripts/ui-tests.sh MuralUITests/TabRestorationUITests`.
final class TabRestorationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["MURAL_RESTORE"] == "1",
            "mexe no estado guardado das janelas do app: rode com TEST_RUNNER_MURAL_RESTORE=1"
        )
    }

    /// Sem `-ApplePersistenceIgnoreState` e com `-uiTestingRestoresWindows` (nos testes a restauração fica desligada): o estado
    /// da janela precisa ser guardado e lido. `-NSQuitAlwaysKeepsWindows YES`
    /// porque, com "fechar janelas ao sair" ligado no sistema, nada voltaria.
    @MainActor
    private func launch(_ argument: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-NSQuitAlwaysKeepsWindows", "YES", argument, "-uiTestingRestoresWindows"]
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        return app
    }

    @MainActor
    private func tab(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: "board-tab").matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    @MainActor
    private func createBoard(_ name: String, in app: XCUIApplication) {
        app.buttons["new-board-button"].firstMatch.click()
        let field = app.textFields["Nome do mural"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("\(name)\r")
        XCTAssertTrue(tab(name, in: app).waitForExistence(timeout: 10), "o mural \(name) abre numa aba")
    }

    @MainActor
    func testOpenTabsComeBackAfterQuitAndRelaunch() throws {
        // O estado guardado da janela fica no identificador do app de verdade: ao fim (também na falha), abre o app com a
        // restauração ligada, fecha todas as abas e sai, para o estado guardado ficar sem as abas deste teste.
        addTeardownBlock {
            let app = self.launch("-uiTestingKeep")
            let tabs = app.buttons.matching(identifier: "board-tab")
            _ = tabs.firstMatch.waitForExistence(timeout: 10)
            var guardCount = 0
            while tabs.count > 0, guardCount < 8 {
                app.typeKey("w", modifierFlags: .command)
                guardCount += 1
            }
            app.typeKey("q", modifierFlags: .command)
            _ = app.wait(for: .notRunning, timeout: 15)
        }
        var app = launch("-uiTesting")
        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o rascunho de exemplo")
        createBoard("Aba Um", in: app)
        createBoard("Aba Dois", in: app)
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 15), "o app sai com ⌘Q")

        app = launch("-uiTestingKeep")
        XCTAssertTrue(tab("Aba Um", in: app).waitForExistence(timeout: 15), "a primeira aba voltou")
        XCTAssertTrue(tab("Aba Dois", in: app).waitForExistence(timeout: 15), "a segunda aba voltou")
    }
}
