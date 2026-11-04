import XCTest

/// A barra da janela, montada em AppKit como a do Safari: a faixa de abas é elástica (ocupa o espaço livre e acompanha a
/// janela), a barra é uma faixa só sobre a janela inteira e os botões não mudam quando a barra lateral abre ou fecha.
final class WindowToolbarUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Abre a cópia de teste numa janela de `width` pt e abre o rascunho de exemplo, para haver uma aba.
    @MainActor
    private func launch(width: Int) -> XCUIApplication {
        let app = XCUIApplication()
        app.terminate()
        // O par de preferência vem antes de `-uiTesting`, como nas outras classes.
        app.launchArguments = [
            "-ApplePersistenceIgnoreState", "YES", "-uiTestingWindowWidth", "\(width)", "-uiTesting",
        ]
        app.launch()
        app.activate()
        let draft = app.descendants(matching: .any)["welcome-draft-entry"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10), "sem abas, a barra lateral abre com o rascunho de exemplo")
        draft.click()
        XCTAssertTrue(app.buttons["The Cottage"].firstMatch.waitForExistence(timeout: 10), "o rascunho abre no mural")
        return app
    }

    private struct ToolbarState {
        /// Quadro da faixa de abas, em pontos da tela.
        var strip: CGRect
        /// Botões da barra à mostra (fora do menu de transbordo), pelo identificador ou, sem ele, pelo rótulo.
        var buttons: [String: CGRect]
    }

    @MainActor
    private func state(of app: XCUIApplication) -> ToolbarState {
        let strip = app.descendants(matching: .any)["board-tab-strip"].firstMatch
        XCTAssertTrue(strip.waitForExistence(timeout: 5), "a faixa de abas existe")
        var buttons: [String: CGRect] = [:]
        // Botões e menus da barra (o zoom e o compartilhar/exportar são menus), fora as abas e o menu de transbordo.
        let toolbar = app.toolbars.firstMatch
        let controls =
            toolbar.buttons.allElementsBoundByIndex + toolbar.menuButtons.allElementsBoundByIndex
            + toolbar.popUpButtons.allElementsBoundByIndex
        for control in controls where control.isHittable {
            let key = control.identifier.isEmpty ? control.label : control.identifier
            guard key != "board-tab", !key.hasPrefix("Fechar aba"), key != "more toolbar items" else { continue }
            buttons[key] = control.frame
        }
        return ToolbarState(strip: strip.frame, buttons: buttons)
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ state: ToolbarState, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let lines = state.buttons.sorted { $0.value.minX < $1.value.minX }
            .map { "\($0.key): x=\(Int($0.value.minX)) w=\(Int($0.value.width)) h=\(Int($0.value.height)) midY=\($0.value.midY)" }
        let text = XCTAttachment(string: "faixa: \(state.strip)\n" + lines.joined(separator: "\n"))
        text.name = name + "-quadros"
        text.lifetime = .keepAlways
        add(text)
    }

    /// Nas larguras 1240 e 1024: com a lista aberta o botão da lista encosta na borda dela e todo o resto começa depois; com a
    /// lista fechada o botão fica logo depois dos semáforos. Os controles são os mesmos nos dois estados, ficam na mesma linha
    /// e nada vai ao menu de transbordo a 1240 pt.
    @MainActor
    func testToolbarFollowsTheSidebarEdge() throws {
        for width in [1240, 1024] {
            let app = launch(width: width)
            let window = app.windows.firstMatch
            XCTAssertEqual(window.frame.width, CGFloat(width), accuracy: 2, "a janela abre na largura pedida")
            let edge = window.frame.minX + 241

            let open = state(of: app)
            attach(app, open, "barra-\(width)-aberta")
            let openButton = try XCTUnwrap(open.buttons["murals-sidebar-button"], "o botão da lista existe, aberta")
            XCTAssertGreaterThanOrEqual(openButton.maxX, edge - 16, "o botão encosta na borda da lista a \(width) pt")
            // 1 pt de folga: quadros com fração de ponto não são regressão.
            XCTAssertLessThanOrEqual(openButton.maxX, edge + 1, "o botão não invade a lista a \(width) pt")
            for (key, frame) in open.buttons where key != "murals-sidebar-button" {
                XCTAssertGreaterThanOrEqual(frame.minX, edge - 1, "\(key) começa depois da borda a \(width) pt")
            }
            XCTAssertGreaterThanOrEqual(open.strip.minX, edge - 1, "a faixa de abas começa depois da borda a \(width) pt")

            app.typeKey("s", modifierFlags: [.command, .control])
            let sidebarSearch = app.descendants(matching: .any)["sidebar-search"].firstMatch
            XCTAssertTrue(sidebarSearch.waitForNonExistence(timeout: 5), "⌃⌘S fecha a barra lateral")
            let closed = state(of: app)
            attach(app, closed, "barra-\(width)-fechada")

            let closedButton = try XCTUnwrap(closed.buttons["murals-sidebar-button"], "o botão da lista existe, fechada")
            let green = window.buttons[XCUIIdentifierFullScreenWindow]
            XCTAssertTrue(green.exists, "o botão verde existe")
            let distance = closedButton.minX - green.frame.maxX
            XCTAssertTrue((4...24).contains(distance), "botão da lista a \(distance) pt do botão verde, esperado de 4 a 24")

            XCTAssertEqual(
                Set(open.buttons.keys), Set(closed.buttons.keys),
                "os mesmos controles com a barra lateral aberta e fechada a \(width) pt")
            let growth = closed.strip.width - open.strip.width
            XCTAssertTrue((80...180).contains(growth), "a faixa cresce \(growth) pt ao fechar a lista, esperado de 80 a 180")
            if width == 1240 {
                XCTAssertFalse(
                    app.toolbars.firstMatch.popUpButtons["more toolbar items"].isHittable,
                    "a 1240 pt nada fica no menu de transbordo")
            }
            // Os glifos ficam na mesma linha: todos os controles com o mesmo centro vertical.
            for state in [open, closed] {
                let centers = state.buttons.values.map(\.midY) + [state.strip.midY]
                if let top = centers.max(), let bottom = centers.min() {
                    XCTAssertLessThanOrEqual(top - bottom, 1, "controles alinhados na vertical a \(width) pt")
                }
            }
            // O grupo da esquerda (histórico) vem antes da faixa e o da direita (galeria, criar) depois.
            for key in ["toolbar-undo", "toolbar-redo"] {
                if let frame = closed.buttons[key] {
                    XCTAssertLessThan(frame.maxX, closed.strip.minX, "\(key) antes da faixa a \(width) pt")
                }
            }
            for key in ["new-board-button", "gallery-grid"] {
                if let frame = closed.buttons[key] {
                    XCTAssertGreaterThan(frame.minX, closed.strip.maxX, "\(key) depois da faixa a \(width) pt")
                }
            }
            app.terminate()
        }
    }

    /// Com o mural aberto a casa toma o lugar de grade e lista; ela leva à galeria (onde grade e lista voltam e a casa some), e
    /// clicar na barra lateral no mesmo mural que já está aberto sai da galeria e volta ao mural.
    @MainActor
    func testHomeReplacesGalleryButtonsAndSameBoardLeavesGallery() throws {
        let app = launch(width: 1240)
        let home = app.buttons["toolbar-home"].firstMatch
        let grid = app.descendants(matching: .any)["gallery-grid"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 5), "com o mural aberto a casa aparece")
        XCTAssertFalse(grid.exists, "e a grade some")
        XCTAssertEqual(home.label, "Todos os Murais")

        home.click()
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "na galeria a grade volta")
        XCTAssertFalse(home.exists, "e a casa some")

        // Clicar no mesmo mural na barra lateral fecha a galeria.
        app.descendants(matching: .any)["welcome-draft-entry"].firstMatch.click()
        XCTAssertTrue(home.waitForExistence(timeout: 5), "de volta ao mural a casa reaparece")
        XCTAssertFalse(grid.exists)
        app.terminate()
    }

    /// O mesmo, com um mural salvo aberto e a galeria ligada pelo botão de grade: clicar de novo na linha dele, na seção
    /// "Murais abertos" ou na lista geral, volta ao mural.
    @MainActor
    func testSavedBoardRowLeavesGalleryWhenAlreadyOpen() throws {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTestingBoards", "3", "-uiTesting"]
        app.launch()
        app.activate()
        let rows = app.buttons.matching(NSPredicate(format: "label == 'Mural 01'"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        rows.firstMatch.click()
        let home = app.buttons["toolbar-home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 10), "com o mural aberto a casa aparece")

        app.descendants(matching: .any)["toolbar-home"].firstMatch.click()
        let grid = app.descendants(matching: .any)["gallery-grid"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5))
        let sidebarRows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'saved-board-entry-' AND label == 'Mural 01'"))
        XCTAssertGreaterThan(sidebarRows.count, 0)
        for index in 0..<sidebarRows.count where sidebarRows.element(boundBy: index).isHittable {
            // Cada linha do mural aberto (uma por seção em que ele aparece) leva de volta ao mural.
            sidebarRows.element(boundBy: index).click()
            XCTAssertTrue(home.waitForExistence(timeout: 5), "a linha \(index) fecha a galeria")
            app.descendants(matching: .any)["toolbar-home"].firstMatch.click()
            XCTAssertTrue(grid.waitForExistence(timeout: 5))
        }
        app.terminate()
    }

    /// Com dois murais abertos a faixa tem duas abas (`board-tab`, com o nome no rótulo) e trocar de aba pelo clique funciona
    /// com o vidro da aba selecionada por trás do botão. A captura anexada serve para ver o vidro.
    @MainActor
    func testTabStripKeepsTabsAccessibleWithGlass() throws {
        let app = XCUIApplication()
        app.terminate()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-uiTestingBoards", "3", "-uiTesting"]
        app.launch()
        app.activate()
        for name in ["Mural 01", "Mural 02"] {
            let row = app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            row.click()
        }
        let tabs = app.descendants(matching: .any).matching(identifier: "board-tab")
        XCTAssertTrue(tabs.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(tabs.count, 2)
        let first = tabs.element(boundBy: 0)
        XCTAssertEqual(first.label, "Mural 01")
        first.click()
        XCTAssertTrue(first.isSelected, "o clique seleciona a aba")
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }
}
