import AppKit
import XCTest

/// O editor como app auxiliar embutido: o item de teste do menu Janela abre o Editor do Mural, que aparece como app próprio
/// (Dock, ⌘-Tab, menus, janela), grava e lê a pasta compartilhada com o Mural sem aviso do sistema e continua aberto quando o
/// Mural fecha. O item só existe nas compilações de desenvolvimento.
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
    func testHelperOpensAsItsOwnAppSharesTheGroupFolderAndOutlivesTheMural() throws {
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

        // Menus próprios do auxiliar (o primeiro é o menu do app, com o nome dele).
        let menuTitles = editor.menuBars.menuBarItems.allElementsBoundByIndex.map(\.title)
        attachText(menuTitles.joined(separator: "\n"), "Menus do auxiliar")
        XCTAssertTrue(menuTitles.contains(helperName), "o menu do app deveria ter o nome do auxiliar: \(menuTitles)")

        // Pasta do grupo: o auxiliar leu o recado que o Mural gravou antes de abri-lo e gravou o dele.
        // O texto do SwiftUI chega à acessibilidade como valor.
        let probe = window.staticTexts["editor-group-probe"].firstMatch
        XCTAssertTrue(probe.waitForExistence(timeout: 5))
        let probeRead = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "leu do Mural “Mural "), object: probe)
        let probeText = { probe.value as? String ?? "" }
        XCTAssertEqual(XCTWaiter.wait(for: [probeRead], timeout: 5), .completed, "prova do grupo: \(probeText())")
        attachText(probeText(), "Pasta do grupo no auxiliar")
        attachScreen("Dock com o Mural e o auxiliar")

        // De volta ao Mural: o item de teste de novo faz o Mural ler o que o auxiliar gravou (registro "EditorAuxiliar").
        openHelperFromMenu(in: mural)
        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 10), "o auxiliar já aberto volta para a frente")

        // ⌘Q no Mural: o auxiliar continua aberto.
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
        attachScreen("Auxiliar depois do Mural fechar")

        editor.terminate()
    }
}
