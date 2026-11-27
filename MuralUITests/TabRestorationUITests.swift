import AppKit
import XCTest

/// As abas abertas voltam depois de sair do app com ⌘Q e abri-lo de novo (o retrato das abas fica guardado no estado da janela).
final class TabRestorationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Sem `-ApplePersistenceIgnoreState`: o estado da janela precisa ser guardado e lido. `-NSQuitAlwaysKeepsWindows YES`
    /// porque, com "fechar janelas ao sair" ligado no sistema, nada voltaria.
    @MainActor
    private func launch(_ argument: String, ignoresState: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments =
            ignoresState
            ? ["-ApplePersistenceIgnoreState", "YES", argument]
            : ["-NSQuitAlwaysKeepsWindows", "YES", argument]
        app.launch()
        app.activate()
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
        // Devolve o estado de janela do app de teste: relança sem restauração e sai, para não deixar abas salvas.
        addTeardownBlock {
            let app = self.launch("-uiTesting", ignoresState: true)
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
