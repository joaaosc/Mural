import AppKit
import XCTest

/// O painel da barra de menus aberto de verdade: a vitrine de murais e a linha "Abrir editor de texto…".
///
/// Abre o painel pelo item do menu Visualizar (o mesmo painel do ícone, no meio da tela): o ícone da barra de menus não é
/// um alvo estável para o XCUITest.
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
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTesting"]
        app.launch()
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

    /// A linha "Abrir editor de texto…" está sempre à vista: um clique nela fecha o painel e abre a janela do editor, vazia.
    /// A janela fica com o menu da barra e a captura é só dela (nunca a tela inteira).
    @MainActor
    func testPanelOpensTheTextEditorWindow() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

        openPanelFromMenu(in: app)
        let coverflow = app.descendants(matching: .any)["menu-bar-coverflow"].firstMatch
        XCTAssertTrue(coverflow.waitForExistence(timeout: 10), "o painel deveria abrir com a vitrine de murais")

        let option = app.descendants(matching: .any)["menu-bar-open-editor"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "a linha do editor está à vista, sem precisar do Tab")
        option.click()

        let editor = app.descendants(matching: .any)["text-editor-window"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "a janela do editor de texto deveria abrir")
        XCTAssertTrue(coverflow.waitForNonExistence(timeout: 10), "o painel fecha ao abrir o editor")
        XCTAssertTrue(app.descendants(matching: .any)["text-editor-word-count"].firstMatch.exists)
        XCTAssertTrue(app.menuBars.firstMatch.exists, "com o editor aberto, o menu da barra continua")

        let window = app.windows["Editor de texto"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 5), "a janela se chama Editor de texto")
        XCTAssertTrue(app.buttons["Colar no mural…"].firstMatch.exists, "o botão Colar no mural… está na barra")
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = "editor-de-texto"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Fecha o editor (vazio, sem pergunta) para os testes seguintes começarem limpos.
        window.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(window.waitForNonExistence(timeout: 5))
    }

    /// Tab realça a linha do editor e Return a abre: o painel fecha e a janela do editor aparece.
    @MainActor
    func testTabThenReturnOpensTheTextEditor() throws {
        let app = launch()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10))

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
        let editor = app.descendants(matching: .any)["text-editor-window"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "Return na linha realçada deveria abrir o editor de texto")
        XCTAssertTrue(coverflow.waitForNonExistence(timeout: 10), "o painel fecha ao abrir o editor")

        // Fecha o editor (vazio, sem pergunta) para os testes seguintes começarem limpos.
        app.windows["Editor de texto"].firstMatch.buttons[XCUIIdentifierCloseWindow].click()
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
