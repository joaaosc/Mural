import AppKit
import XCTest

/// O editor como app auxiliar embutido: o item de teste do menu Janela abre o Editor do Mural, que aparece como app próprio
/// (Dock, ⌘-Tab, menus, janela) com o editor de texto completo e continua aberto quando o Mural fecha. O item só existe nas
/// compilações de desenvolvimento.
final class EditorHelperUITests: XCTestCase {
    private let helperIdentifier = "com.joaocosta.Mural.Editor"
    private let helperName = "Editor do Mural"
    private let menuItemTitle = "Abrir Editor Auxiliar (teste)"

    override func setUpWithError() throws {
        // Cada verificação é uma evidência independente: uma falha não esconde as seguintes.
        continueAfterFailure = true
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launch()
        app.activate()
        app.assertDefaultWindowSize()
        return app
    }

    /// Abre o auxiliar pelo item de teste do menu Janela, como o editor de texto em `TextEditorUITests`.
    @MainActor
    private func openHelperFromMenu(in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: menuItemTitle).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o item de teste deveria estar em um menu da barra")
        let menuIsHittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [menuIsHittable], timeout: 5), .completed)
        menu.click()
        app.menuItems[menuItemTitle].click()
    }

    @MainActor
    private func attachScreen(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    @MainActor
    private func attachText(_ text: String, _ name: String) {
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testHelperOpensAsItsOwnAppWithTheFullEditorAndOutlivesTheMural() throws {
        let mural = launch()
        // O auxiliar pelo caminho, dentro do Mural em teste: pelo identificador, o XCTest pode achar outra cópia construída.
        let muralURL = try XCTUnwrap(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural").first?.bundleURL)
        let editor = XCUIApplication(url: muralURL.appending(path: "Contents/Helpers/\(helperName).app"))
        editor.terminate()

        openHelperFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o auxiliar deveria abrir na frente")
        let window = editor.windows[helperName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do auxiliar deveria abrir")

        // App próprio: política normal (Dock e ⌘-Tab), nome próprio e pacote dentro do Mural.
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: helperIdentifier).first
        XCTAssertEqual(running?.activationPolicy, .regular)
        XCTAssertEqual(running?.localizedName, helperName)
        XCTAssertTrue(
            running?.bundleURL?.path.hasSuffix("Mural.app/Contents/Helpers/\(helperName).app") == true,
            "o auxiliar deveria rodar de dentro do Mural: \(running?.bundleURL?.path ?? "sem caminho")")

        // O Dock mostra um item com o nome do auxiliar, ao lado do Mural.
        let dock = XCUIApplication(bundleIdentifier: "com.apple.dock")
        let dockItems = dock.descendants(matching: .any)
        let helperInDock = dockItems.matching(NSPredicate(format: "label == %@ OR title == %@", helperName, helperName))
        XCTAssertTrue(helperInDock.firstMatch.waitForExistence(timeout: 5), "o Dock deveria ter o item do auxiliar")

        // Menus próprios do auxiliar: o do app com o nome dele, e Formatar com o negrito e o itálico do editor.
        let menuTitles = editor.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title)
        attachText(menuTitles.joined(separator: "\n"), "Menus do auxiliar")
        XCTAssertTrue(menuTitles.contains(helperName), "o menu do app deveria ter o nome do auxiliar: \(menuTitles)")
        XCTAssertTrue(menuTitles.contains("Formatar"), "o auxiliar deveria ter o menu Formatar: \(menuTitles)")

        // O editor completo: o campo, a contagem de palavras e a barra com "Colar no mural…".
        XCTAssertTrue(window.descendants(matching: .any)["text-editor-window"].firstMatch.waitForExistence(timeout: 5))
        let field = window.textViews.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "o campo de texto do editor")
        field.click()
        field.typeText("Visita à obra")
        let count = window.descendants(matching: .any)["text-editor-word-count"].firstMatch
        let threeWords = NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", "3 palavras", "3 palavras")
        let counted = XCTNSPredicateExpectation(predicate: threeWords, object: count)
        XCTAssertEqual(XCTWaiter.wait(for: [counted], timeout: 5), .completed, "a contagem acompanha o texto")
        XCTAssertTrue(window.buttons["Colar no mural…"].firstMatch.exists, "o botão Colar no mural… está na barra")
        attachScreen("Editor do Mural com o editor completo")

        // ⌘Q no Mural: o auxiliar continua aberto, com o texto.
        mural.activate()
        mural.typeKey("q", modifierFlags: .command)
        if !mural.wait(for: .notRunning, timeout: 15) {
            attachScreen("Mural não saiu pelo ⌘Q")
            mural.terminate()
        }
        XCTAssertEqual(mural.state, .notRunning)
        XCTAssertTrue(
            editor.state == .runningForeground || editor.state == .runningBackground,
            "o auxiliar deveria continuar aberto depois que o Mural fecha")
        XCTAssertTrue(window.exists, "a janela do auxiliar continua")
        XCTAssertEqual(field.value as? String, "Visita à obra", "com o texto")
        attachScreen("Auxiliar depois do Mural fechar")

        // Sem texto, sair não pergunta nada.
        field.click()
        editor.typeKey("a", modifierFlags: .command)
        editor.typeKey(.delete, modifierFlags: [])
        editor.terminate()
    }
}
