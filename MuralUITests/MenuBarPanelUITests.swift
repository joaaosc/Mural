import AppKit
import XCTest

/// O painel da barra de menus aberto de verdade: a vitrine de murais e a linha "Abrir editor de texto…", que abre o Editor do
/// Mural (o editor como app separado, o padrão dos Ajustes).
///
/// Abre o painel pelo item do menu Visualizar (o mesmo painel do ícone, no meio da tela): o ícone da barra de menus não é
/// um alvo estável para o XCUITest. O auxiliar é achado pelo caminho, dentro do Buvard em teste (`XCUIApplication(url:)`).
final class MenuBarPanelUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // Ignora o estado salvo de execuções anteriores. O par vem primeiro: depois de "-uiTesting", o macOS o leria como
        // valor daquele argumento.
        // A opção "Abrir o editor de texto como app separado" fica ligada, qualquer que seja o valor guardado.
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-editorAsSeparateApp", "YES", "-uiTesting"]
        app.launchInPortuguese()
        app.activate()
        openExampleBoardIfNeeded(in: app)
        app.assertDefaultWindowSize()
        return app
    }

    /// Sem abas, a janela abre com a barra lateral de murais à mostra: abre o rascunho de exemplo (que passa a ser o mural da
    /// aba ativa, e por isso o do centro da vitrine) e fecha a barra lateral.
    @MainActor
    private func openExampleBoardIfNeeded(in app: XCUIApplication) {
        let exampleCard = app.buttons["The Cottage"].firstMatch
        let back = app.buttons["Voltar"].firstMatch
        if exampleCard.waitForExistence(timeout: 2) || back.exists { return }

        let draftEntry = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draftEntry.waitForExistence(timeout: 10), "o rascunho de exemplo deveria aparecer na barra lateral")
        draftEntry.click()
        let openedBoard = NSPredicate { _, _ in exampleCard.exists || back.exists }
        let expectation = XCTNSPredicateExpectation(predicate: openedBoard, object: nil)
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 10),
            .completed,
            "o rascunho de exemplo deveria abrir no mural"
        )
        let sidebarButton = app.buttons["murals-sidebar-button"].firstMatch
        XCTAssertTrue(sidebarButton.waitForExistence(timeout: 5), "o botão da barra lateral fica ao lado dos semáforos")
        sidebarButton.click()
        XCTAssertTrue(draftEntry.waitForNonExistence(timeout: 5), "o botão fecha a barra lateral")
    }

    /// O Editor do Buvard de dentro do Buvard em teste, fechado antes de começar.
    @MainActor
    private func helper() throws -> XCUIApplication {
        let muralURL = try XCTUnwrap(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural").first?.bundleURL)
        let editor = XCUIApplication(url: muralURL.appending(path: "Contents/Helpers/Editor do Buvard.app"))
        editor.terminate()
        return editor
    }

    @MainActor
    private func openPanelFromMenu(in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()

        let menu = app.menuBars.menuBarItems
            .containing(.menuItem, identifier: "Abrir Painel de Murais")
            .firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o comando do painel deveria estar em um menu da barra")
        let menuIsVisible = NSPredicate(format: "isHittable == true")
        let menuIsHittable = XCTNSPredicateExpectation(predicate: menuIsVisible, object: menu)
        XCTAssertEqual(
            XCTWaiter.wait(for: [menuIsHittable], timeout: 5), .completed,
            "a barra de menus oculta aparece quando o ponteiro chega ao topo da tela"
        )
        menu.click()
        app.menuItems["Abrir Painel de Murais"].click()
    }

    /// O botão da barra da janela abre o mesmo painel, e Esc o fecha.
    @MainActor
    func testToolbarButtonOpensThePanel() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        let button = app.buttons["toolbar-panel"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "o botão do painel fica na barra da janela")
        button.click()
        let coverflow = app.descendants(matching: .any)["menu-bar-coverflow"].firstMatch
        XCTAssertTrue(coverflow.waitForExistence(timeout: 10), "o botão deveria abrir o painel com a vitrine de murais")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(coverflow.waitForNonExistence(timeout: 10), "Esc fecha o painel")
    }

    /// A linha "Abrir editor de texto…" está sempre à vista: um clique nela fecha o painel e abre o Editor do Buvard, o app
    /// separado, com o editor vazio. A captura é só da janela dele (nunca a tela inteira).
    @MainActor
    func testPanelOpensTheTextEditorWindow() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let editor = try helper()

        openPanelFromMenu(in: app)
        let coverflow = app.descendants(matching: .any)["menu-bar-coverflow"].firstMatch
        XCTAssertTrue(coverflow.waitForExistence(timeout: 10), "o painel deveria abrir com a vitrine de murais")

        let option = app.descendants(matching: .any)["menu-bar-open-editor"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "a linha do editor está à vista, sem precisar do Tab")
        option.click()

        XCTAssertTrue(editor.wait(for: .runningForeground, timeout: 15), "o Editor do Buvard deveria abrir na frente")
        XCTAssertTrue(coverflow.waitForNonExistence(timeout: 10), "o painel fecha ao abrir o editor")
        let runningHelper = NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural.Editor").first
        let launched = HelperLocalization.forHelper(at: runningHelper?.bundleURL, running: runningHelper)
        let window = editor.windows[launched.appName].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "a janela do editor se chama \(launched.appName)")
        XCTAssertTrue(window.descendants(matching: .any)["text-editor-window"].firstMatch.exists, "com o editor de texto")
        XCTAssertTrue(window.descendants(matching: .any)["text-editor-word-count"].firstMatch.exists)
        XCTAssertTrue(window.buttons[launched.pasteButton].firstMatch.exists, "o botão \(launched.pasteButton) está na barra")
        XCTAssertTrue(editor.menuBars.firstMatch.exists, "com o editor na frente, o menu da barra é o dele")
        let text = window.textViews.firstMatch.value as? String ?? ""
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "editor-de-texto"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Fecha o auxiliar sem mexer no rascunho guardado para os testes seguintes começarem limpos.
        editor.terminate()
        XCTAssertTrue(editor.wait(for: .notRunning, timeout: 10))
        // Em sandbox o Buvard não repassa `-uiTesting` ao auxiliar: se ele já guardava um rascunho real da pessoa, não tocamos nele.
        if !text.isEmpty {
            throw XCTSkip("o Editor do Buvard já abriu com um rascunho guardado; não esvaziamos rascunhos reais")
        }
    }

    /// Tab realça a linha do editor e Return a abre: o painel fecha e o Editor do Buvard aparece.
    @MainActor
    func testTabThenReturnOpensTheTextEditor() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))
        let editorApp = try helper()

        openPanelFromMenu(in: app)
        let coverflow = app.descendants(matching: .any)["menu-bar-coverflow"].firstMatch
        XCTAssertTrue(coverflow.waitForExistence(timeout: 10), "o painel deveria abrir com a vitrine de murais")
        let row = app.descendants(matching: .any)["menu-bar-open-editor"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(row.isSelected, "a linha só é realçada pelo Tab")

        app.typeKey(.tab, modifierFlags: [])
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 5), .completed, "Tab deveria realçar a linha do editor")

        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(editorApp.wait(for: .runningForeground, timeout: 15), "Return na linha realçada deveria abrir o Editor do Buvard")
        let runningHelper = NSRunningApplication.runningApplications(withBundleIdentifier: "com.joaocosta.Mural.Editor").first
        let launched = HelperLocalization.forHelper(at: runningHelper?.bundleURL, running: runningHelper)
        let editor = editorApp.windows[launched.appName].firstMatch.descendants(matching: .any)["text-editor-window"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "com o editor de texto")
        XCTAssertTrue(coverflow.waitForNonExistence(timeout: 10), "o painel fecha ao abrir o editor")

        // Fecha o auxiliar (vazio, sem pergunta) para os testes seguintes começarem limpos.
        editorApp.terminate()
    }

    /// Espera a linha ficar (ou deixar de ficar) realçada; devolve se chegou lá no prazo.
    @MainActor
    private func waitUntil(_ row: XCUIElement, isSelected: Bool, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "isSelected == %@", NSNumber(value: isSelected))
        return XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: row)], timeout: timeout) == .completed
    }

    /// Tab alterna: realça a linha do editor e, de novo, devolve o realce à vitrine; ⇧Tab dá a volta no sentido contrário.
    /// O realce nunca fica preso na linha.
    @MainActor
    func testTabAlternatesBetweenTheCoverflowAndTheEditorRow() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        openPanelFromMenu(in: app)
        let coverflow = app.descendants(matching: .any)["menu-bar-coverflow"].firstMatch
        XCTAssertTrue(coverflow.waitForExistence(timeout: 10), "o painel deveria abrir com a vitrine de murais")
        let row = app.descendants(matching: .any)["menu-bar-open-editor"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertFalse(row.isSelected, "o painel abre com o realce na vitrine")

        app.typeKey(.tab, modifierFlags: [])
        XCTAssertTrue(waitUntil(row, isSelected: true), "Tab deveria realçar a linha do editor")
        app.typeKey(.tab, modifierFlags: [])
        XCTAssertTrue(waitUntil(row, isSelected: false), "o segundo Tab deveria devolver o realce à vitrine")
        app.typeKey(.tab, modifierFlags: .shift)
        XCTAssertTrue(waitUntil(row, isSelected: true), "⇧Tab na vitrine deveria dar a volta para a linha do editor")
        app.typeKey(.tab, modifierFlags: .shift)
        XCTAssertTrue(waitUntil(row, isSelected: false), "⇧Tab na linha deveria voltar à vitrine")
        XCTAssertTrue(coverflow.exists, "andar entre as etapas não fecha o painel")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(coverflow.waitForNonExistence(timeout: 5), "Esc na vitrine fecha o painel")
    }

    /// Esc anda em duas etapas: primeiro tira o realce da linha do editor; só na vitrine ele fecha o painel.
    @MainActor
    func testEscapeLeavesTheEditorRowBeforeClosingThePanel() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        openPanelFromMenu(in: app)
        let coverflow = app.descendants(matching: .any)["menu-bar-coverflow"].firstMatch
        XCTAssertTrue(coverflow.waitForExistence(timeout: 10), "o painel deveria abrir com a vitrine de murais")
        let row = app.descendants(matching: .any)["menu-bar-open-editor"].firstMatch

        app.typeKey(.tab, modifierFlags: [])
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 5), .completed, "Tab deveria realçar a linha do editor")

        app.typeKey(.escape, modifierFlags: [])
        let notSelected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == false"), object: row)
        XCTAssertEqual(XCTWaiter().wait(for: [notSelected], timeout: 5), .completed, "o primeiro Esc deveria tirar o realce")
        XCTAssertTrue(coverflow.exists, "o primeiro Esc não fecha o painel")

        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(coverflow.waitForNonExistence(timeout: 5), "o segundo Esc, já na vitrine, fecha o painel")
    }

    /// O rodapé do painel oferece Sair do Buvard, logo à direita dos Ajustes. Não clica: sair derrubaria o app em teste.
    @MainActor
    func testFooterOffersQuitNextToSettings() {
        let app = launch()
        openPanelFromMenu(in: app)

        let settings = app.buttons["menu-bar-settings"].firstMatch
        let quit = app.buttons["menu-bar-quit"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), "o rodapé deveria oferecer os Ajustes")
        XCTAssertTrue(quit.waitForExistence(timeout: 5), "o rodapé deveria oferecer Sair do Buvard")
        XCTAssertGreaterThanOrEqual(quit.frame.minX, settings.frame.maxX, "Sair fica à direita da engrenagem")
        XCTAssertEqual(quit.frame.midY, settings.frame.midY, accuracy: 4, "os dois ficam na mesma linha")

        app.typeKey(.escape, modifierFlags: [])
    }

    /// O atributo de foco do teclado da acessibilidade; `XCUIElement` não o expõe como propriedade no macOS.
    private func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    /// Tab e ⇧Tab só andam entre as etapas do conteúdo: os botões do rodapé são só para o mouse.
    @MainActor
    func testTabNeverFocusesTheFooter() {
        let app = launch()
        openPanelFromMenu(in: app)

        let showAll = app.buttons["menu-bar-show-all"].firstMatch
        XCTAssertTrue(showAll.waitForExistence(timeout: 10), "o rodapé deveria oferecer Todos os murais")
        XCTAssertTrue(showAll.isEnabled)

        app.typeKey(.tab, modifierFlags: [])
        XCTAssertFalse(hasKeyboardFocus(showAll), "Tab não deveria focar Todos os murais: ele só realça a linha do editor")
        app.typeKey(.tab, modifierFlags: .shift)
        XCTAssertFalse(hasKeyboardFocus(showAll), "⇧Tab na primeira etapa não deveria focar nenhum botão do rodapé")
        app.typeKey(.tab, modifierFlags: [])
        app.typeKey(.space, modifierFlags: [])

        let coverflow = app.descendants(matching: .any)["menu-bar-coverflow"].firstMatch
        XCTAssertFalse(
            coverflow.waitForNonExistence(timeout: 2),
            "Espaço não deveria ativar Todos os murais: o painel continua aberto")
    }
}
