import XCTest

/// A tela de boas-vindas da primeira abertura. Em modo de teste ela nunca aparece sozinha (os outros testes de interface usam as
/// preferências reais do app e dependem disso); aqui ela é aberta pelo menu Ajuda.
final class WelcomeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    private func launch(appearance: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        var args = ["-ApplePersistenceIgnoreState", "YES"]
        if let appearance { args += ["-appAppearance", appearance] }
        args.append("-uiTesting")
        app.launchArguments = args
        addTeardownBlock { @MainActor in app.terminate() }
        app.launchInPortuguese()
        app.activate()
        app.assertDefaultWindowSize()
        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o rascunho de exemplo")
        return app
    }

    /// Escolhe um comando da barra de menus, achando o menu pelo comando. A barra fica oculta até o ponteiro chegar ao topo.
    @MainActor
    private func chooseMenuCommand(_ title: String, in app: XCUIApplication) {
        app.activate()
        let menuBar = app.menuBars.firstMatch
        XCTAssertTrue(menuBar.waitForExistence(timeout: 5), "a barra de menus do app deveria existir")
        menuBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).hover()
        let menu = app.menuBars.menuBarItems.containing(.menuItem, identifier: title).firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "o comando \(title) deveria estar em um menu da barra")
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: menu)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "o menu deveria aparecer no topo da tela")
        menu.click()
        app.menuItems[title].firstMatch.click()
    }

    @MainActor
    private func attachWindow(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Com `-uiTesting` a folha não aparece sozinha, nem depois do tempo que a janela leva para assentar: sem isso, ela cobriria
    /// a janela de todos os outros testes.
    @MainActor
    func testSheetDoesNotAppearByItselfWhileTesting() throws {
        let app = launch()
        // A regra espera ~0,8 s antes de decidir: dá o dobro disso com a janela já de pé.
        let sheet = app.descendants(matching: .any)["welcome-sheet"].firstMatch
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 3), "a folha de boas-vindas não deveria abrir em modo de teste")
    }

    /// Ajuda › Boas-vindas ao Buvard abre a folha; Continuar passa pelas quatro páginas (a demonstração de cada uma aparece), a
    /// última diz Começar, e Começar fecha a folha.
    @MainActor
    func testHelpMenuOpensSheetAndWalksThroughFourPages() throws {
        let app = launch()
        chooseMenuCommand("Boas-vindas ao Buvard", in: app)

        let sheet = app.descendants(matching: .any)["welcome-sheet"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5), "o menu Ajuda deveria abrir a folha de boas-vindas")
        let next = app.buttons["welcome-next"].firstMatch
        let back = app.buttons["welcome-back"].firstMatch
        let skip = app.buttons["welcome-skip"].firstMatch
        XCTAssertTrue(skip.exists, "Pular fica sempre à vista")
        XCTAssertFalse(back.isEnabled, "na primeira página não há para onde voltar")

        for page in 1...4 {
            let demo = app.descendants(matching: .any)["welcome-demo-\(page)"].firstMatch
            XCTAssertTrue(demo.waitForExistence(timeout: 5), "a página \(page) deveria mostrar a demonstração dela")
            let dots = app.descendants(matching: .any)["welcome-page-dots"].firstMatch
            XCTAssertEqual(dots.label, "Página \(page) de 4")
            attachWindow(of: app, named: "boas-vindas-pagina-\(page)")
            if page < 4 {
                XCTAssertEqual(next.label, "Continuar")
                next.click()
            }
        }
        XCTAssertEqual(next.label, "Começar", "na última página o botão principal diz Começar")
        XCTAssertTrue(skip.exists, "Pular também fica à vista na última página")
        XCTAssertTrue(back.isEnabled)

        next.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Começar fecha a folha")
    }

    /// Esc pula: a folha fecha sem passar pelas páginas.
    @MainActor
    func testEscapeSkips() throws {
        let app = launch()
        chooseMenuCommand("Boas-vindas ao Buvard", in: app)
        let sheet = app.descendants(matching: .any)["welcome-sheet"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5), "Esc pula a folha")
    }

    /// Modo claro: valida controles interativos de vidro em cada página (desenhar, tabela↔pizza, parágrafos e paleta ao vivo).
    @MainActor
    func testLightAppearanceAndInteractiveStageControls() throws {
        let app = launch(appearance: "light")
        chooseMenuCommand("Boas-vindas ao Buvard", in: app)

        let sheet = app.descendants(matching: .any)["welcome-sheet"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        let next = app.buttons["welcome-next"].firstMatch

        // Página 1: alterna para Desenhar e volta a Mover.
        let drawMode = app.buttons["welcome-mode-draw"].firstMatch
        XCTAssertTrue(drawMode.waitForExistence(timeout: 5))
        drawMode.click()
        app.buttons["welcome-mode-arrange"].firstMatch.click()
        attachWindow(of: app, named: "boas-vindas-claro-1")
        next.click()

        // Página 2: alterna Barras → Tabela → Pizza.
        let tableMode = app.buttons["welcome-data-table"].firstMatch
        XCTAssertTrue(tableMode.waitForExistence(timeout: 5))
        tableMode.click()
        attachWindow(of: app, named: "boas-vindas-claro-2-tabela")
        app.buttons["welcome-data-pie"].firstMatch.click()
        attachWindow(of: app, named: "boas-vindas-claro-2-pizza")
        next.click()

        // Página 3: alterna o dobramento de parágrafos na sala de leitura.
        let foldToggle = app.buttons["welcome-reading-fold"].firstMatch
        XCTAssertTrue(foldToggle.waitForExistence(timeout: 5))
        attachWindow(of: app, named: "boas-vindas-claro-3")
        foldToggle.click()
        next.click()

        // Página 4: troca de paleta ao vivo no palco e restaura Neutro para manter o estado limpo.
        let warm = app.buttons["welcome-theme-warm"].firstMatch
        XCTAssertTrue(warm.waitForExistence(timeout: 5))
        warm.click()
        attachWindow(of: app, named: "boas-vindas-claro-4-quente")
        app.buttons["welcome-theme-neutral"].firstMatch.click()

        next.click()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 5))
    }
}
